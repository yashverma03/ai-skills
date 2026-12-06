---
name: job-scoring
description: Score all Pending jobs against candidate preferences (experience, salary, location, role/tech-stack fit) by calling the local backend API and persisting score + analysis for each job.
model: sonnet
effort: medium
---

## Setup

- Read `min_experience_years`, `max_experience_years`, `expected_ctc_lpa`, and `shortlist_cap` from `/home/yash/yash-files/code-personal/job-tracker/job-tracker/data/resume-input.json`.
- Base URL for all API calls: `http://localhost:20001/api/v1`
- This is a pure API-driven workflow — no file or code changes, only HTTP calls against the local backend.
- The backend persists everything directly to the database, so once the update call succeeds the job is scored.
- Work in a fresh, new `/tmp/job-scoring-<timestamp>/` directory (timestamp from `date +%s`) — never write into an existing file or folder.
- Do not use sub-agents or parallel agents/tool calls; process all jobs sequentially, yourself.

## Step 1 — Fetch all Pending jobs

- Call the jobs list endpoint filtered to `status=Pending` with a limit high enough to get everything in one page:

```bash
curl -s "http://localhost:20001/api/v1/jobs?status=Pending&page=1&limit=10000"
```

- This returns:

```json
{
  "items": [
    {
      "id": 2317,
      "title": "Software Engineer I A - GBS IND",
      "companyName": "Bank of America",
      "location": "Chennai, Tamil Nadu, India",
      "description": "...",
      "...": "other fields you can ignore"
    }
  ],
  "total": 42,
  "page": 1,
  "pageSize": 1000
}
```

- From each item in `items`, take only these five fields: `id`, `title`, `description`, `location`, `companyName`.
- Ignore every other field on the job object.

## Step 2 — Analyze each job

You are a job fit scorer.

- For every job, read the full title and description first, then analyze it against the [Scoring Rules](#scoring-rules) and filter accordingly.
- No job may be scored or rejected without its description having been read, and the title and location alone are never enough.
- Broad role category and city can often be read from the title and location, but salary, years of experience, work authorization, education and tech stack are usually stated only in the description, so read it carefully for each before applying a gate.
- Apply the score values (rule 1), hard gates (rule 2), additional checks (rule 3) and missing-information handling (rule 4).
- Produce a `score` (0 or 100) and an `analysis` string for each job, following the analysis requirements (rule 5).
- Work through the batch files one at a time, appending each batch's results to `results.json` before moving to the next.

## Step 3 — Cap the shortlist at the top {shortlist_cap} jobs

- Collect every job from Step 2 that scored 100.
- Apply the shortlist cap rules (rule 6) in the [Scoring Rules](#scoring-rules).
- Re-read the full descriptions only for the jobs that scored 100, and only if more than {shortlist_cap} jobs need ranking.

## Step 4 — Update the job via the dedicated AI-scoring endpoint

- Before updating, verify that `results.json` has exactly one entry for every job fetched in Step 1 (same count, no missing or duplicate ids). If any job is missing, go back and score it first.
- For each job you scored, call the dedicated job-scoring update endpoint using its `id`, sending **only** the `score` and `analysis` fields — do not send any other field, and do not touch any other job than the one whose `id` you are updating:

```bash
curl -s -X PATCH "http://localhost:20001/api/v1/jobs/2317/score" \
  -H "Content-Type: application/json" \
  -d '{
    "score": 100,
    "analysis": "Tech Stack: Java/Spring Boot | Tech Stack Type: Single. Backend engineer role in Chennai with \"2-4+ years\" experience overlapping candidate range."
  }'
```

- `score` must be an integer, either `0` or `100` — any other value is rejected with a 400.
- `analysis` must be a 1-3 concise sentence string covering why the job is or isn't a fit, following the analysis requirements (rule 5) in the [Scoring Rules](#scoring-rules) — if it fails, name every check that failed, not just the first one. Do not send generic or templated analyses.
- Repeat this call once per job fetched in Step 1, using that job's own `id` and its own computed `score`/`analysis` from `results.json` (after the Step 3 top-{shortlist_cap} cap has been applied).

## Scoring Rules

All scoring rules live in this section. Steps 2–4 refer to them by number.

### 1. Scoring rule

- The score is binary: 100 if the job is a fit, 0 if it is not.
- Return a score of 0 if ANY hard gate below applies.
- If NO hard gate applies, return a score of 100.

### 2. Hard gates (score = 0 if ANY of the following are true)

Return a score of 0 and a short analysis stating which gate failed if ANY of the following are true:

- **Excluded role.** The role is primarily one of: Frontend, QA, Testing, Support, Technical Support, Customer Engineer, Embedded, Firmware, Hardware, Salesforce, Consulting, Cyber Security, Blockchain, AI Research, Data Scientist, Data Analyst, ML Engineer, Pure DevOps, Pure Cloud, Full Stack (frontend-heavy), Engineering Manager, Product Manager, Product Engineer, Forward Deployed Engineer, Architect, Solutions Engineer, Staff Engineer, Principal Engineer, Founding Engineer, CTO, SDE III/IV or Software Development Engineer III/IV, Distinguished Engineer, or any VP/AVP/Associate VP level role.
- **Excluded title words.** The job title contains any of the words/phrases listed below.
  - Match whole word(s) in consecutive order, case-insensitive, in the title only.
  - Example: "lead" matches "Tech Lead", but "lead" does not match inside "leadership".
  - Excluded words/phrases: "manager", "principle", "principal", "lead", "architect", "firmware", "sde 3", "sde 4", "sde iii", "sde iv", "sde 3 developer", "sde 3 engineer", "sde 4 developer", "sde 4 engineer", "sde iii developer", "sde iii engineer", "sde iv developer", "sde iv engineer", "sde 5", "sde v", "sde 5 developer", "sde 5 engineer", "sde v developer", "sde v engineer", "sde 6", "sde vi", "sde 6 developer", "sde 6 engineer", "sde vi developer", "sde vi engineer", "development engineer 3", "development engineer 4", "development engineer 5", "development engineer 6", "development engineer iii", "development engineer iv", "development engineer v", "development engineer vi", "developer 3", "developer 4", "developer 5", "developer 6", "developer iii", "developer iv", "developer v", "developer vi", "engineer 3", "engineer 4", "engineer 5", "engineer 6", "engineer iii", "engineer iv", "engineer v", "engineer vi", "staff software", "staff developer", "staff engineer", ".net developer", ".net engineer", ".net software", "asp.net", "golang developer", "golang", "go developer", "c# developer", "c# engineer", "c++ developer", "c++ engineer", "rust", "ruby on rails", "ruby developer", "php", "laravel", "python developer", "python developers", "python dev", "python engineer", "python software developer", "python fullstack developer", "python full stack engineer", "python fullstack engineer", "python django developer", "django developer", "django backend developer", "django engineer", "flask developer", "fastapi developer", "fast api developer", "fastapi engineer", "pyspark developer", "pyspark engineer", "qa engineer", "qa", "Quality", "quality assurance", "sdet", "test", "embedded", "consultant", "consulting", "scala developer", "scala engineer", "mulesoft", "intern", "support engineer", "support developer", "customer engineer", "hardware", "cyber security", "blockchain", "ai research", "data scientist", "data analyst", "data engineer", "data associate", "MLOps", "devops engineer", "cloud engineer", "forward deployed", "solutions engineer", "founding engineer", "cto", "distinguished engineer", "associate vp", "vice president", "vp", "avp", "svp", "Scientist", "junior", "director", "leader", "leadership", "tester", "testing", "internship", "instructor", "teaching", "trainer", "apprentice", "partner", "Network Developer", "Network Engineer", "UI Developer", "Mgr", "Data Science Engineer", "frontend developer", "frontend engineer", "frontend software", "account executive", "business executive", "operation executive", "operations executive", "business development executive", "channel sales executive", "operation associate", "operations associate", "business associate", "business analyst", "business development", "sales development representative", "banking operation", "banking operations", "content marketing", "product sales", "product designer", "business partner", "customer success", "recruiter", "human resource", "human resources", "hr business partner", "head", "security engineer", "investigator", "investigators", "pricing strategist", "fraud strategist", "legal entity", "strategy and operations", "strategy operations", "operations strategy", "accounting analyst", "accounting analysts", "accounting associate", "accounting associates", "operations specialist", "operations specialists", "operations analyst", "operations analysts", "customer support", "systems administrator", "systems administrators", "product accountant", "risk analyst", "risk analysts", "underwriter", "underwriters", "solutions architecture", "strategic business", "business strategy", "researcher", "security developer", "security specialist", "cyber security engineer", "cyber security developer", "cyber security specialist", "penetration testing", "pen testing", "penetration tester", "hacker", "ethical hacker", "chief", "cxo", "designer", "coordinator", "claims", "technical writer", "sales representative", "sales associate", "account manager", "marketing manager", "digital marketing", "seo specialist", "social media manager", "copywriter", "brand manager", "public relations", "telecaller", "telesales", "talent acquisition", "payroll", "compensation and benefits", "hr generalist", "hr manager", "hr specialist", "accountant", "bookkeeper", "auditor", "tax consultant", "controller", "treasury", "financial analyst", "paralegal", "attorney", "lawyer", "legal counsel", "compliance officer", "receptionist", "office assistant", "executive assistant", "personal assistant", "secretary", "front desk", "nurse", "physician", "pharmacist", "dentist", "therapist", "clinical trial", "medical officer", "teacher", "professor", "tutor", "cashier", "waiter", "waitress", "chef", "housekeeping", "barista", "bartender", "front office", "hotel manager", "store manager", "driver", "warehouse", "logistics", "supply chain", "procurement", "purchasing manager", "delivery executive", "machinist", "welder", "electrician", "plumber", "mechanic", "photographer", "videographer", "illustrator", "graphic designer", "customer service representative", "call center", "field agent", "teller", "loan officer", "actuary", "insurance agent", "real estate agent", "property manager", "leasing consultant", "chemist", "biologist", "lab technician", "doctor", "surgeon", "veterinarian", "optometrist", "physiotherapist", "psychologist", "psychiatrist", "nutritionist", "dietitian", "police officer", "firefighter", "army officer", "military", "pilot", "flight attendant", "cabin crew", "judge", "magistrate", "journalist", "news anchor", "librarian", "archivist", "social worker", "counselor", "event planner", "event manager", "wedding planner", "tour guide", "travel agent", "fashion designer", "interior designer", "fitness trainer", "yoga instructor", "farmer", "tailor", "barber", "hairstylist", "beautician", "security guard", "janitor", "carpenter", "mason", "translator", "interpreter", "priest", "market research", "economist", "statistician", "community manager", "growth marketing", "performance marketing", "brand ambassador", "investor relations", "corporate communications", "internal communications", "change management", "vendor management", "category management", "inventory management", "merchandiser", "retail associate", "store associate", "supervisor", "maintenance technician", "facilities management", "construction worker", "machine operator", "assembler", "sanitation worker", "domestic worker", "medical attendant".
- **Excluded tech stack.** Any mandatory tech stack requirement is in the excluded list in rule 3 (Tech stack fit).
- **Employment type.** Employment type is Part-time, Internship (or an "Intern" title), or Voluntary/Volunteer.
  - Contract and temporary roles are NOT excluded by this gate — do not zero a job just because it is a contract position.
- **Degree.** The job explicitly requires a degree more restrictive than a standard 4-year B.Tech (e.g. requires a Master's/PhD, or excludes B.Tech holders).
- **Work authorization.** The job explicitly requires work authorization/visa for a country other than India (candidate holds an India visa and can work in India only).
- **Experience.** Years of experience is explicitly mentioned in the job title or description and the candidate's {min_experience_years}-{max_experience_years} years does not fall within the stated range.
  - Phrasings: experience requirements can appear in many different phrasings and places throughout the title and description (not just a single dedicated field), e.g. "minimum X years", "at least X years", "X+ years", "X-Y years of experience", "preferred experience: X years", "X years of experience in <tech stack>", "0-X years", "junior/entry-level (X-Y years)", "senior (X+ years)", "X YOE", "X+ YOE", "X-Y YOE", "YOE: X", "X yrs", "X-Y yrs".
  - Title: job titles frequently encode a YOE band directly (e.g. "Software Engineer II (3-5 Yrs)", "Senior Developer - 8+ Yrs", "SDE 1 (0-2 years)"). Always check the title in addition to the description; a title-encoded range is just as much a signal as one buried in the body.
  - Scan: scan the entire title and description for every such mention, not just the first one, then resolve them with the precedence below.
  - Single number: "X+ years" or "minimum X years" means minimum = X with no upper bound.
  - Preferred: "preferred X years" is the same kind of signal as a stated requirement, not ignored just because it says "preferred".
  - Ignore: years that are not a requirement for the candidate (e.g. "the company has 20 years of history").
  - Precedence when different mentions disagree:
    1. A range encoded in the title.
    2. Otherwise the overall/total experience stated for the role.
    3. Otherwise, if only per-technology mentions exist, the one with the highest minimum.
    - A higher number for a single technology never overrides a lower overall range stated for the role.
  - Education tiers:
    - Some postings state different YOE requirements depending on education level (e.g. "Bachelor's + 5 years, or Master's + 3 years, or PhD + 0 years", "B.Tech with 4-7 years / M.Tech with 2-5 years").
    - The candidate holds a standard 4-year B.Tech (no Master's/PhD), so always resolve these to the Bachelor's/B.Tech-tier requirement specifically, and ignore the Master's/PhD-tier numbers entirely (a lower YOE tied to a Master's/PhD does not apply to the candidate and must not be used to avoid this gate).
    - If a posting gives a YOE band tied to Master's/PhD only, with no separate Bachelor's-tier number stated, treat the Master's/PhD number as the applicable requirement since that is the only number given.
  - Overlap rule: only gate on this if the candidate's {min_experience_years}-{max_experience_years} years range does not overlap at all with the determined (Bachelor's-tier, where applicable) minimum-maximum range, i.e. gate only if the job's minimum is above {max_experience_years} or the job's maximum is below {min_experience_years}.
- **Salary.** Salary is explicitly mentioned in the job description and is below {expected_ctc_lpa} LPA.
- **Location.** Location is explicitly mentioned and is not allowed.
  - A location is allowed if any phrase listed below appears in it as whole, consecutive word(s), case-insensitive (e.g. "Bengaluru, India" and "US-Remote" pass).
  - A location is also allowed if it is exactly one of: "india", "na" (nothing else; "West Bengal, India" is not allowed).
  - If a posting lists several locations, it passes if at least one is allowed.
  - If the location is outside India and the job is not remote, it is not allowed.
  - Allowed phrases: "delhi", "new delhi", "ncr", "national capital region", "gurgaon", "gurugram", "noida", "greater noida", "gautam buddh nagar", "faridabad", "ghaziabad", "manesar", "sonipat", "sonepat", "bahadurgarh", "haryana", "uttar pradesh", "bangalore", "bengaluru", "bengalore", "banglore", "bangaluru", "bengalooru", "whitefield", "electronic city", "marathahalli", "koramangala", "hebbal", "yelahanka", "bellandur", "sarjapur", "devanahalli", "singahalli", "karnataka", "hyderabad", "secunderabad", "cyberabad", "hitec city", "gachibowli", "madhapur", "kondapur", "serilingampalli", "kukatpally", "miyapur", "manikonda", "uppal", "khairatabad", "telangana", "pune", "pimpri", "chinchwad", "hinjewadi", "hinjawadi", "mumbai", "navi mumbai", "bombay", "thane", "andheri", "goregaon", "borivali", "malad", "powai", "vashi", "airoli", "panvel", "kalyan", "bhiwandi", "bandra", "kurla", "ghatkopar", "mulund", "vikhroli", "maharashtra", "chennai", "madras", "sholinganallur", "guindy", "ambattur", "mambalam", "siruseri", "tambaram", "perungudi", "tamil nadu", "multiple locations", "multiple", "remote", "location", "unknown".

### 3. Additional checks (score = 0 if ANY of these fail)

These are just as much hard gates as the hard gates in rule 2, not something that merely nudges the score.

- **Role fit** — Must match.
  - Determine this from both the job title and the job description (the description often reveals the true nature of the role even when the title alone is ambiguous or generic).
  - Matches: Backend Engineer, Software Engineer, Software Development Engineer, Backend Developer, Platform Engineer (backend-focused), Java Developer, Spring Boot Developer, Node.js Developer, Full Stack Developer (backend-heavy).
  - Small amounts of DevOps, AI, Cloud, or Data work are acceptable if backend engineering remains the primary responsibility — anything else does not match.
- **Tech stack fit** — Must match. Pass only jobs where every mandatory tech stack requirement is one the candidate knows. When in doubt, fail: it is better to skip a relevant job than to pass an irrelevant one.
  - **Step 1: List the mandatory tech stack requirements.**
    - Read the title and the full description. Mandatory means a backend language, runtime or framework the role is built around or explicitly requires ("must have", "required", "strong experience in", "X developer", the core stack in the responsibilities).
    - Priority when they disagree: a stack named in the title, then the requirements/must-have section, then the responsibilities.
    - Optional skills are not checked at all. Skip anything stated as good to have, nice-to-have, optional, preferred, bonus, plus, "exposure to" or "familiarity with", even if it is in the excluded list (e.g. "Python is a plus" does not fail the job). Also skip generic boilerplate such as "proficiency in at least one programming language".
    - Not tech stack requirements, so never listed: frontend frameworks and frontend-only JavaScript/TypeScript (React, Angular, Vue, HTML, CSS), databases and SQL, cloud, containers, CI/CD, messaging, caching, shell/Bash, Terraform/YAML and other tools.
    - An either/or list ("Java, Node.js or Go", "at least one of Java, Python, Go") is one requirement. It is met by picking an allowed option, so the other options in that list are not mandatory.
  - **Step 2: Check every listed requirement against these lists.** Match by meaning, not exact words: aliases, spellings and versions are the same technology. Java and JavaScript are different technologies.
    - **Allowed:**
      - Node.js family: Node.js (Node, NodeJS), server-side JavaScript or TypeScript, Express, NestJS, Fastify, Koa, Hapi, Deno, Bun.
      - Java family: Java (Core Java, Java 8-21, J2EE, Jakarta EE), Spring, Spring Boot, Spring MVC/Cloud/Data/Security/WebFlux, Hibernate, JPA, JVM, Maven, Gradle, Quarkus, Micronaut, Vert.x.
    - **Excluded:** Python (Django, Flask, FastAPI, PySpark, Celery), C#/.NET/.NET Core/ASP.NET, Go/Golang, C, C++, Rust, Ruby/Ruby on Rails, PHP/Laravel/Symfony/WordPress, Scala, Kotlin, Elixir, Erlang, Perl, Swift, Objective-C, Dart/Flutter, React Native, Android, iOS, Salesforce Apex, SAP ABAP, MuleSoft.
  - **Step 3: Decide.** If no mandatory backend stack is found (not stated), the check passes. Otherwise pass only if all of these are true; otherwise fail:
    - Every mandatory requirement is in the allowed list (anything not in it, even if not in the excluded list, fails).
    - No mandatory requirement is in the excluded list.
    - Every either/or list has at least one allowed option.
  - Start every analysis (score 0 or 100) with the result in this format, followed by the rest of the analysis:
    - `Tech Stack: <mandatory requirements, or Not stated> | Tech Stack Type: <Single / Multiple / Flexible / Not stated>.`
    - Examples:
      - `Tech Stack: Java/Spring Boot | Tech Stack Type: Single.`
      - `Tech Stack: Node.js + Java | Tech Stack Type: Multiple.`
      - `Tech Stack: Java or Node.js or Go | Tech Stack Type: Flexible.`
      - `Tech Stack: Java + Python | Tech Stack Type: Multiple.` (fails: Python is excluded)
      - `Tech Stack: Not stated | Tech Stack Type: Not stated.` (passes)
- **Company quality** — Must pass.
  - Fails if the company is an obvious service/third-party/staffing/consulting agency (i.e. it builds software for other companies rather than its own product), or is known for a poor engineering reputation or a toxic work culture.
  - If nothing about company quality can be inferred, treat this check as passing.
  - Guidance:
    - IT services/outsourcing firms (e.g. Accenture, TCS, Infosys, Wipro, Cognizant, Capgemini, NTT DATA, HCL) fail.
    - Staffing/recruiting vendors fail, as does any posting that says it is hiring "for our client".
    - A product company's or bank's own India centre (GCC) counts as its own product and passes.
    - Quote the posting text that shows the company type; do not reject a company on its name alone.
- **Red flags** — Must pass. Fails if the posting mentions a 6-day work week, rotational shifts, night shifts, on-call as a major responsibility, or "immediate joiners only".
- **Work mode** — Always passes. Remote, Hybrid, and Onsite are all acceptable with no preference.

The job is a fit (score 100) only if every check above passes. If any single check fails, the score is 0.

### 4. Missing information

If information for a gate criterion (experience, salary, or location) is not mentioned in the job posting:

- Skip that gate entirely — do not assume it fails.
- Do not penalize its absence anywhere else in scoring either.
- Only gate on information that is explicitly present.

### 5. Analysis requirements (apply to every score, 0 or 100)

- **Quote the evidence.**
  - The `analysis` must cite the concrete evidence from the posting that drove the decision, in quotes where possible: the experience phrase (e.g. `"5+ years of experience"`), the primary stack found (e.g. `Java/Spring/Kafka`), the salary or location text, the red-flag phrase, or the exact words showing a services/staffing company.
  - For a 100, name the matched stack, the stated (or "not stated") experience range, and the role type.
- **No generic analyses.**
  - Never write a template reason such as "role/tech stack does not match", "does not match backend profile", or the same sentence for multiple jobs.
  - Never give a company-wide reason ("X is a services firm") without evidence from that specific posting (e.g. what the job description says about building for clients).
  - Each analysis must be specific to that one job's text.
- If a job fails several checks, name every failed check with its own evidence, not just the first one.
- If you cannot find evidence for a rejection in the description, the job has not failed that gate — do not zero it on assumption.

### 6. Shortlist cap rules

- The end result must never exceed {shortlist_cap} jobs with a score of 100, regardless of how many passed Step 2.
- If {shortlist_cap} or fewer jobs scored 100, keep all of them as-is and do not demote any.
- If more than {shortlist_cap} jobs scored 100, re-evaluate only that shortlisted set (never the jobs that already scored 0) more strictly, comparing them against each other rather than against a pass/fail bar.
- Keep the `Tech Stack: ... | Tech Stack Type: ...` prefix at the start of every demoted job's analysis.
- Rank them by how closely they match the candidate's profile and requirements, weighing: strongest tech-stack fit (roles whose mandatory stack is only Java/Spring Boot or only Node.js/TypeScript first, then roles needing both), best experience-range fit, strongest role fit (pure backend focus over roles with heavier DevOps/AI/Cloud/Data admixture), company/product quality, and location preference match.
- The top {shortlist_cap} keep their score of 100.
- Every shortlisted job outside the top {shortlist_cap} is demoted to score 0, with an analysis noting it was cut during the top-{shortlist_cap} ranking despite passing the initial hard gates, plus a short note on what made the kept jobs rank higher (e.g. stronger stack fit, better experience fit).
