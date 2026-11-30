# Human Visual Review Checklist

This checklist is intentionally neutral. Do not assume that computational similarity, confidence, or a folder label is correct. Fill the fields while inspecting the actual image evidence.

## Shared record fields

- `Review ID`: from `review_inventory.csv` or a category CSV.
- `Pair/Candidate ID`: pair or candidate identifier, when applicable.
- `Image path(s)`: safe relative paths from the CSV.
- `Reviewer`: name or initials.
- `Review date`: free text.

## Pair-level questions

For each pair item, answer every question:

| Field | Allowed / suggested entries | Your entry |
|---|---|---|
| Review ID | `RV-xxxx`; pair ID also recorded | |
| Same original photograph? | Confirmed same photo / Likely same source / Similar appearance only / Different images / Uncertain / Not reviewed | |
| Different photos of same cacao sample or batch? | Confirmed same source / Likely same source / Similar appearance only / Different images / Uncertain / Not reviewed | |
| Merely visually similar? | Yes / No / Uncertain / Not reviewed | |
| Recorded class plausible for left image? | Plausible / Questionable / Uncertain / Requires expert review | |
| Recorded class plausible for right image? | Plausible / Questionable / Uncertain / Requires expert review | |
| Fermentation stage visually ambiguous? | Yes / No / Uncertain / Requires expert review | |
| Suitable for evaluation? | Yes / No / Uncertain / Requires expert review | |
| Reviewer notes | Free text; describe observable factors only | |
| Reviewer confidence | High / Moderate / Low / Not reviewed | |

## Single-image questions

For well-fermented errors, high-confidence errors, and validator overlap images without a pair question:

| Field | Allowed / suggested entries | Your entry |
|---|---|---|
| Review ID | `RV-xxxx` | |
| Recorded class plausible? | Plausible / Questionable / Uncertain / Requires expert review | |
| Predicted class plausible visually? | Plausible / Questionable / Uncertain / Requires expert review / Not applicable | |
| Fermentation stage visually ambiguous? | Yes / No / Uncertain / Requires expert review | |
| Visible image-quality concern? | Yes / No / Uncertain / Not reviewed | |
| Suitable for evaluation? | Yes / No / Uncertain / Requires expert review | |
| Reviewer notes | Free text; describe observable factors only | |
| Reviewer confidence | High / Moderate / Low / Not reviewed | |

## Validator-specific questions

Use these in addition to the pair-level questions for `validator_overlap_review.csv`:

| Field | Allowed / suggested entries | Your entry |
|---|---|---|
| Exact duplicate evidence reviewed? | Yes / Not reviewed | |
| pHash similarity evidence reviewed? | Yes / Not reviewed | |
| Previously known overlap appears consistent with image evidence? | Yes / No / Uncertain / Not reviewed | |
| Visual similarity independently confirmed? | Confirmed same photo / Likely same source / Similar appearance only / Different images / Uncertain / Not reviewed | |
| Independence concern? | Yes / No / Uncertain / Requires expert review | |

## Interpretation reminders

- "Confirmed same photo" requires visual evidence, not only pHash distance.
- pHash distance alone cannot prove shared origin, leakage, or label correctness.
- Confidence alone cannot prove that a prediction is reliable or unreliable.
- Folder-derived labels are recorded labels, not expert-verified ground truth.
- Leave `Not reviewed` wherever inspection was not performed.

## Blank review log template

| Review ID | Pair/candidate ID | Same photo? | Same source? | Similar only? | Recorded class plausible? | Ambiguous stage? | Suitable? | Notes | Confidence |
|---|---|---|---|---|---|---|---|---|---|
| | | | | | | | | | |
| | | | | | | | | | |
| | | | | | | | | | |
| | | | | | | | | | |
| | | | | | | | | | |
