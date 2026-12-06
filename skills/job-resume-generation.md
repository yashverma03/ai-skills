---
name: job-resume-generation
description: Generate tailored resume content (summary, experience bullets, skills) for all To Apply jobs without a custom resume, by calling the local backend API, persisting the content per job, and triggering PDF generation.
model: sonnet
effort: medium
argument-hint: "[job id]"
---

## Config

Every value used below is defined here. Wherever the instructions mention a `{NAME}` from this table, substitute its value.

| Name | Value |
| --- | --- |
| `{BASE_URL}` | `http://localhost:20001/api/v1` |
| `{RESUME_INPUT_FILE}` | `/home/yash/yash-files/code-personal/job-tracker/job-tracker/data/resume-input.json` |
| `{RUN_DIR_PREFIX}` | `/tmp/job-resume-generation-` (append `date +%s`) |
| `{JOB_STATUS}` | `To Apply` |
| `{JOBS_PAGE_LIMIT}` | `10000` |
| `{BATCH_SIZE}` | `5-10` jobs per batch file |
| `{DEFAULT_RESUME_ONLY_DOMAINS}` | `wellfound.com` (and subdomains) |
| `{MIN_DESCRIPTION_CHARS}` | `50` (cleaned description) |
| `{LINE_CHARS}` | `110` characters per rendered line, including spaces |
| `{SUMMARY_MAX_CHARS}` | `220` (2 lines) |
| `{TOTAL_BULLET_LINES}` | `21-22` rendered lines across all experience bullets |
| `{MAX_SKILLS}` | `20` |
| `{MAX_ATTEMPTS}` | `3` attempts per job |
| `{MAX_VALIDATION_RETRIES}` | `5` rejected saves per job |

Fields read from `{RESUME_INPUT_FILE}`: `years_of_experience`, `base_summary`, `experience` (each entry's `title`, `company`, `duration`, `base_bullets`), and `skills`.

## Overview

This is a pure API-driven workflow — no file or code changes, only HTTP calls against the local backend. The backend persists the generated content directly to the database and renders the PDF from the stored content, so once the calls in Step 4 succeed the job's resume is done.

Endpoints used (all under `{BASE_URL}`):

| Purpose | Call |
| --- | --- |
| Fetch jobs | `GET /jobs` |
| Save resume content | `PATCH /jobs/{id}` with `resumeData` |
| Generate the PDF | `POST /resumes/{id}/pdf` |

## Do not use sub-agents or parallel processing

Do **not** spawn sub-agents (Agent tool) and do **not** run parallel tool calls to tailor resumes — not even a small pool of them. Sub-agents each pay for their own system prompt, tool schemas, and a full re-statement of the resume rules, which multiplies token usage far more than the actual tailoring costs. Process every job yourself, sequentially, directly in this conversation, one batch at a time. This is intentionally a single-threaded workflow, in exchange for lower token usage. Time taken is not a concern; token usage is.

## Managing context window across many jobs

Job descriptions are long and there can be many of them — do not let every prior job's full description linger in context. Use temp files as working memory instead of the conversation itself.

**Use a unique run directory every time.** Before writing anything, create `{RUN_DIR_PREFIX}<timestamp>/`, taking the timestamp from `date +%s` rather than from memory. Do not reuse a fixed path across runs or within the same run. All temp files below live inside that one run directory.

1. After fetching jobs (Step 1), immediately write the trimmed job list (`id`, `title`, `description`, `url` only) to a single temp file, e.g. `jobs.json`. Do not keep the full fetched payload anywhere.
2. Split that file into batches of `{BATCH_SIZE}`, written as separate small temp files (e.g. `batch_0.json`, `batch_1.json`, ...).
3. Process **one batch file at a time**: read it, generate the resume content for every job in it per Step 2, and append the `{id, summary, experienceBullets, skills}` results to a running results temp file (e.g. `results.json`) — write after every batch so partial progress survives.
4. Once a batch's results are written, do not re-read or re-quote that batch's job descriptions again.
5. Send the Step 4 API calls for a batch right after its results are written (using the compact results), so progress is persisted to the backend incrementally.
6. Clean up (remove) the entire run directory at the end of the run.

Do not sacrifice quality for context savings. Every job's full description is read once, and every rule below is followed properly.

## Step 1 — Fetch the jobs needing a resume

**Single-job mode:** this skill receives an optional argument: `$ARGUMENTS`. If the argument is a job id, process only that job. This is a regeneration, so it overwrites any existing content and PDF, regardless of the job's status or whether a resume was already generated. Fetch the job through the list endpoint with `search=<id>` and without the status or `isCustomResumeGenerated` filters. The search also matches ids loosely, so pick the item whose `id` exactly equals the argument. Then continue with Step 2 using that single job.

**All-jobs mode:** if the argument is empty, fetch every eligible job as described below.

In all-jobs mode, call the jobs list endpoint filtered to `status={JOB_STATUS}` and `isCustomResumeGenerated=false`, with a limit high enough to return everything in one page:

```bash
curl -s -G "{BASE_URL}/jobs" \
  --data-urlencode "status={JOB_STATUS}" \
  --data-urlencode "isCustomResumeGenerated=false" \
  --data-urlencode "page=1" \
  --data-urlencode "limit={JOBS_PAGE_LIMIT}"
```

This returns:

```json
{
  "items": [
    {
      "id": 2317,
      "title": "Software Engineer I A - GBS IND",
      "url": "https://...",
      "description": "...",
      "...": "other fields you can ignore"
    }
  ],
  "total": 42,
  "page": 1,
  "pageSize": 10000
}
```

From each item, take only `id`, `title`, `description`, and `url`. Ignore every other field, including any existing `resumeData`. Skip any job whose `description` is empty.

## Step 2 — Generate resume content for each job

For every job, first clean its description: unescape HTML entities, remove `<script>`/`<style>` blocks, strip HTML tags and inline CSS blocks (`{...}`), collapse repeated spaces and tabs, drop blank lines, and collapse multiple blank lines into one. Then:

- If the job's `url` hostname matches `{DEFAULT_RESUME_ONLY_DOMAINS}`, the platform does not accept custom resumes. Do not generate content; go straight to Step 4b for this job.
- If the cleaned description is shorter than `{MIN_DESCRIPTION_CHARS}` characters, there is not enough signal to tailor a resume. Do not generate content; go straight to Step 4b for this job.
- Otherwise, generate the content as described below.

### Resume content rules

You are tailoring a candidate's resume content for a specific job application. The output must be highly ATS (Applicant Tracking System) compliant. Use the job's `title` and its cleaned `description` from the batch file as the job to tailor for. The description may still contain boilerplate or irrelevant text, so extract only the relevant responsibilities, requirements, and keywords, and ignore the noise. Keywords or phrases that the description emphasizes may be wrapped in "**". Treat anything wrapped that way as a high-priority keyword to match against.

**Candidate's base summary:** `base_summary` from `{RESUME_INPUT_FILE}`. Rewrite and tighten it to match the job, and do not invent facts that are not grounded in it or in the base work experience below.

**Candidate's base work experience:** do not invent new roles, companies, or dates. Only rewrite and select bullets to emphasize what is most relevant to the job. Render each entry from `experience` as:

```
{index starting at 0}. {title} at {company} ({duration}):
   - {base_bullet}
   - {base_bullet}
```

**Candidate's full skills list:** `skills` from `{RESUME_INPUT_FILE}`, joined with ", ".

**General rules:**

- Fine-tune the summary, work experience, and skills strictly based on the job description.
- Match as many relevant keywords from the job description as possible — you may use closely aligned or related terms already implied by the candidate's real experience, but never fabricate work experience achievements, metrics, tools, or facts that are not grounded in the candidate's base data above.
- Do not duplicate the same point, keyword, or phrase across the summary, work experience, and skills.
- Vary the language across bullets so the resume doesn't read as repetitive or templated. Do not start multiple bullets with the same or near-synonymous verb (e.g. "Implemented" repeated across entries) — track the opening verb of every bullet you write across the entire resume and make sure no verb (or close synonym like "Built"/"Developed"/"Created" used interchangeably) is reused more than once. Draw from a wide range of strong, specific action verbs (e.g. Architected, Engineered, Optimized, Automated, Migrated, Streamlined, Spearheaded, Reduced, Scaled, Diagnosed, Redesigned) and pick the one that most precisely matches what was actually done, not just whichever comes to mind first. Each bullet should also differ in structure/rhythm from the others, not just in its opening word, so the section doesn't feel like the same sentence repeated with different nouns.
- This resume must fit on one page and should read as tight and focused, not dense. The length constraints below (summary line count, per-entry bullet count, skill count) exist specifically to enforce that. Treat them as hard limits, not targets to aim near — going over is a failure even if the content is good. Favor being selective over being comprehensive: it's always better to cut a mediocre bullet than to keep it just to fill space.
- Line length: for every constraint below that is expressed in "lines", one line is `{LINE_CHARS}`. This is a rendering-width limit, not a sentence-count limit. A single long sentence that runs past that width wraps onto a second rendered line and counts as 2 lines, even if it is grammatically one sentence.
- Bold markup: in experience bullets, wrap the specific metric substrings (numbers, percentages, dollar amounts, counts — e.g. "63%", "$1B+", "30M+", "4 hours to 30 minutes") in double asterisks, e.g. "reducing manual review by **63%**". Only wrap the metric itself, never surrounding words, and only use this in experience bullets. This markup is stripped out and rendered as bold text by the PDF generator, not shown literally — so the "**" characters themselves do NOT count toward the character/line limits above; count only the visible text inside and around them.

**Output.** Produce structured output with the following fields:

- "summary": exactly 2 lines and no more, so the summary text must be at most `{SUMMARY_MAX_CHARS}` characters in total. Summarize the candidate in terms that directly match what the job description is looking for. The summary must always explicitly state that the candidate has the number of years of work experience given by `years_of_experience` (for example, "... with <years_of_experience> years of experience in ..."). This fact must appear every time, regardless of the job title or the seniority implied by the job description. Before finalizing, count the actual character length and cut/tighten until it is at or under `{SUMMARY_MAX_CHARS}` characters.
- "experienceBullets": one array of bullets per experience entry above, in the same order and same count of entries as the input (the number of entries in `experience`). The candidate's base bullets for each job are a menu of everything they *could* say, not a checklist you must cover — you must be aggressively selective and drop most of them, keeping only the few that are most relevant to this specific job description. Never carry over a base bullet just because it exists, and never shorten/compress bullets just to fit more of them in — a resume with too many bullets reads as bulky and unfocused, which is worse than one with fewer, stronger bullets.
  - Pick the number of bullets per entry based on the seniority implied by that entry's title, not on how many base bullets happen to exist for it: an internship-level title gets 1-2 bullets, a junior-level title gets 4-5 bullets, and a regular/senior (non-junior, non-intern) title gets 4-5 bullets. If a title doesn't clearly match any of these levels, use judgment based on how senior it reads.
  - Each bullet should typically fit within 1 rendered line (about `{LINE_CHARS}`), but a bullet may run up to 2 rendered lines (about `{SUMMARY_MAX_CHARS}` characters) if it genuinely needs the space to convey a strong, specific, keyword-relevant point — do not pad or artificially split bullets just to hit a line count. Prioritize a few high-impact, keyword-rich bullets over many thin ones.
  - Order the bullets within each entry from most impressive/impactful to least impressive — front-load the strongest, most quantified, most job-relevant achievement as the first bullet, and place comparatively weaker or more routine bullets toward the end. A reader skimming only the first bullet of each entry should see the single most compelling point for that role.
  - Total rendered line count across ALL experience bullets combined (every entry's bullets summed together, counting each bullet's own 1-2 rendered lines as defined above) must land at `{TOTAL_BULLET_LINES}` — not fewer, not more. This is a hard target, not a range to stay under: use it to decide how many bullets each entry gets and how much each bullet can say. Before finalizing, add up the actual rendered line count across every bullet in every entry and adjust (trim a bullet, drop one, or let a strong bullet run to 2 lines) until the total is within that range.
- "skills": a JSON array of individual skill strings (one skill per array element — never a single joined/comma-separated string), at most `{MAX_SKILLS}` skills, front-loaded with the most important/relevant skills first and progressively less important ones toward the end (the first few entries are what a recruiter skimming the list will actually read), with no grouping or categorization. Be selective, not exhaustive — do not just return most of the candidate's skills list. The candidate's skills list above is the skill pool — it is the only source of skills; every entry you output must trace back to something in that pool. Do not introduce a language, framework, library, tool, platform, or any other technology that is absent from the pool, even if the job description names it and even if the candidate's work experience seems to imply familiarity with it — if it is not in the pool, it does not go in the output, no exceptions. Build it with these steps:

  1. From the pool, select only the skills that are actually relevant to this job description. Drop everything else, even if it's a fine general skill — irrelevant skills waste space.
  2. For each selected skill, check whether the job description (including anything wrapped in "**") refers to the same thing using different wording, a different abbreviation/expansion, or a closely-related/adjacent variant (e.g. the pool has "Postgres" and the JD says "PostgreSQL"; the pool has "React" and the JD says "React.js"; the pool has "CI/CD" and the JD says "Continuous Integration"). When it does, normalize that pool skill's phrasing to match the job description's terminology so the keyword match is exact. This is a rewording step only — it must still name the same underlying skill that was already in the pool, never a different one.
  3. The output must not exceed `{MAX_SKILLS}` entries; if step 1 selects more, keep only the most relevant ones.

## Step 3 — Record results

Append `{id, summary, experienceBullets, skills}` for each job to the results temp file before moving to the next batch.

## Step 4 — Persist and generate the PDF

Make at most `{MAX_ATTEMPTS}` attempts per job in total across 4a and 4b (each regenerate-and-save plus PDF call counts as one). Retries of a save that the backend rejects with a validation error are not counted as attempts. They have their own limit, described in 4a. After the limits are reached, leave the job as-is, note it for the final report, and move on to the next job — one job's failure must not abort the run.

### 4a — Save the resume content

For each job with generated content, call the existing job update endpoint using its `id`, sending **only** `resumeData` (containing `summary`, `experienceBullets`, and `skills`) — do not send any other field and do not touch any other job than the one whose `id` you are updating:

```bash
curl -s -X PATCH "{BASE_URL}/jobs/2317" \
  -H "Content-Type: application/json" \
  -d '{
    "resumeData": {
      "summary": "Backend engineer with 3 years of experience building scalable Java/Spring Boot services ...",
      "experienceBullets": [
        ["Architected ... reducing manual reporting by **40%**", "..."],
        ["Automated ... from **30 minutes** to **5 minutes**", "..."]
      ],
      "skills": ["Java", "Spring Boot", "PostgreSQL"]
    }
  }'
```

The backend validates `resumeData` before saving it. It checks that `summary`, `experienceBullets`, and `skills` are all present, that the number of bullet arrays matches the experience entries, and basic length limits: the summary length, the number of bullets per entry, each bullet's length, the number of skills, and each skill's length. A bad payload is rejected with a 400, and the response lists every violated rule, for example `{"resumeData": ["summary is 98 characters; it must be 111-220.", "skills has 25 entries; it must have 1-20."]}`.

When you get a 400, read every error message, fix all of the listed problems in that job's content while still following every rule in Step 2, and send the PATCH request again. Repeat until the request succeeds. Do not change the content in any way that violates the rules just to get it accepted, and stop after `{MAX_VALIDATION_RETRIES}` rejected attempts for the same job.

### 4b — Generate the PDF

Once 4a succeeds (or immediately, for the `{DEFAULT_RESUME_ONLY_DOMAINS}` and too-short-description jobs from Step 2, which have no content to save), trigger PDF generation. The backend renders the PDF from the data stored on the job, or falls back to the default resume when there is none, and marks the job's resume as generated:

```bash
curl -s -X POST "{BASE_URL}/resumes/2317/pdf"
```

A 200 response with an `error` field, or a non-2xx response, counts as a failed attempt. If the error says the resume would span more than one page, the content was too long: regenerate that job's content more tightly (respecting every rule in Step 2), save it again with 4a, and retry this call. For any other failure, just retry the call.

## Final report

After all jobs are processed and the run directory is removed, report: the number of jobs fetched, the number of resumes generated, the number that used the default resume (`{DEFAULT_RESUME_ONLY_DOMAINS}` or short description), and the `id` and error of any job that failed.
