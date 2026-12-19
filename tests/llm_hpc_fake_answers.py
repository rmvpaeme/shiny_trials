#!/usr/bin/env python3
"""Write simulated HPC answers for an exported job (tests only).

  python3 tests/llm_hpc_fake_answers.py <job dir> [runs]

Answers are schema-shaped and deliberately imperfect: run 5 always fails (a
no-vote), and run 4 of a mint request spells the canonical differently, so the
import exercises the consensus rather than a trivial 5/5.

FAKE_ADVERSARIAL=1: a substance mint names its clusters with synonyms of
registry substances ("Acetaminophen", "Metformin hydrochloride", "Rifampin",
"Paracetamol 500 mg film-coated tablets") instead of "Fake ...", so the test can
prove the snap at --materialise puts them on the registry entity.
"""
import json, os, re, sys

job_dir = sys.argv[1]
runs = int(sys.argv[2]) if len(sys.argv) > 2 else 5
job = json.load(open(os.path.join(job_dir, "job.json")))
kind = job["pass"]
os.makedirs(os.path.join(job_dir, "results"), exist_ok=True)
out = {r: open(os.path.join(job_dir, "results", "run%d.jsonl" % r), "w") for r in range(1, runs + 1)}

ADVERSARIAL = os.environ.get("FAKE_ADVERSARIAL") == "1"
SYNONYMS = ["Acetaminophen", "Metformin hydrochloride", "Rifampin",
            "Paracetamol 500 mg film-coated tablets"]

def members(user):
    # Only the numbered strings; a substance mint appends a numbered list of
    # reference substances, which are not members.
    user = user.split("\n\nReference substances")[0]
    return [m.group(1) for m in re.finditer(r"^\d+\. (.*?)(?:  \[|$)", user, re.M)]

for n_req, line in enumerate(open(os.path.join(job_dir, "requests.jsonl"))):
    req = json.loads(line)
    user = req["user"]
    for r in range(1, runs + 1):
        if r == runs:
            rec = {"custom_id": req["custom_id"], "run": r, "ok": False, "content": None,
                   "finish_reason": None, "error": "simulated failure"}
        else:
            if kind.endswith("_adjudicate"):
                # runs 1-3 pick candidate 2, run 4 candidate 1: a 3/5 choice
                ans = {"chosen_index": 1 if r == 4 else 2, "confidence": 0.9, "reason": "fake"}
            elif kind.endswith("_assign"):
                # every other string abstains, so the mint stage has work
                pick = 0 if int(req["custom_id"][:2], 16) % 2 else 1
                if "sponsor" in kind:   # sponsors all abstain: the mint, B2 and native stages get work
                    pick = 0
                ans = {"chosen_index": pick, "confidence": 0.9, "reason": "fake"}
            elif kind.endswith("_mint"):
                m = members(user)
                canon = "Fake " + (m[0] if m else "x")[:40]
                if "sponsor" in kind:   # English-looking, so the native stage has work
                    # no punctuation: native_pick refuses a name with , ; ( ) /
                    canon = "Fake University of " + re.sub(r"[,;()/]", " ", (m[0] if m else "x")[:30]).strip()
                if ADVERSARIAL and "substance" in kind:
                    canon = SYNONYMS[n_req % len(SYNONYMS)]
                if r == 4:
                    canon = canon.upper() + " GmbH" if "sponsor" in kind else canon.upper()
                if "sponsor" in kind and n_req == 0 and r >= 3:
                    # the first sponsor request is a 2-2 tie: disputed, so B2 has work
                    canon = "Zebra Different Organisation Number Two"
                key = "substance_type" if "substance" in kind else "entity_type"
                cl = {"canonical": canon, "member_indices": list(range(1, len(m) + 1)),
                      key: "unknown", "confidence": 0.9, "reason": "fake"}
                if "substance" in kind:
                    cl["ref_index"] = 0
                ans = {"clusters": [cl]}
            elif kind.endswith("_split"):
                # split on ' / ' (verbatim pieces), else the whole string
                s = re.search(r"Sponsor string:\n(.*)", user).group(1)
                parts = [p.strip() for p in re.split(r"\s+/\s+", s) if p.strip()]
                ans = {"parts": parts if len(parts) > 1 else [s], "confidence": 0.9, "reason": "fake"}
            elif kind.endswith("_native"):
                # a 'native name': 'University' -> 'Universiteit', else an echo
                en = re.search(r"English name: (.*)", user).group(1)
                ans = {"native_name": en.replace("University", "Universiteit"), "confidence": 0.9}
            elif kind.endswith("_translate"):
                ans = {"english_name": re.search(r"Organisation: (.*)", user).group(1), "confidence": 0.9}
            else:  # consolidate: merge the first two, leave the rest alone
                n = len(members(user))
                ans = {"merge_into": [1, 1] + list(range(3, n + 1)), "confidence": [0.9] * n, "reason": "fake"}
            rec = {"custom_id": req["custom_id"], "run": r, "ok": True,
                   "content": json.dumps(ans), "finish_reason": "stop", "error": None}
        out[r].write(json.dumps(rec) + "\n")
for f in out.values():
    f.close()
open(os.path.join(job_dir, "results", "complete.json"), "w").write("{}")
