# Paperless

Core registers `LAOO_PAPERLESS`, company menu group `82`, feature `PAPERLESS` and package `STANDARD`. The normal company subscription and role assignment flow determines access. The seed creates the action catalog without granting roles, users or companies access.

| MenuCode | หน้าจอ | ScreenType | Route | Actions |
| --- | --- | --- | --- | --- |
| 82001 | ออกแบบแบบฟอร์ม | 1 CRUD | `/company/paperless/form-designer` | VIEW, CREATE, EDIT, DELETE |
| 82002 | กรอกเอกสาร | 4 Document Header–Detail | `/company/paperless/document-entry` | VIEW, CREATE, EDIT, DELETE |
| 82003 | ทะเบียนรายการที่กรอก | 3 ShowOnly | `/company/paperless/submission-register` | VIEW |

All three project menus start inactive. NB085 enables each menu in the feature migration that delivers its screen, API and tests. Core owns the public routes, permission catalog and entitlement checks. The Paperless API must enforce the current company, subscription, menu action and permitted record scope on every request.

## Document Control read boundary

Use the authenticated `GET /api/company/document-control/library?search=...` to select a published, effective revision that the caller can see. It enforces library menu `48006/VIEW`, company, audience and expiry. The existing response includes `id`, `documentNo`, `title` and `revisionNo`. The document ID identifies the document, not the revision.

On publishing a form, the Paperless server must revalidate the exact selected document ID and revision number under the caller's identity. Reject a stale selection and let the user select the current revision. Store the company, document ID, document number, revision number and title snapshot with the immutable form version. Pin each submission to the form version so historical entries keep their original reference. Download and file access remain with Document Control. A future need for a stable revision ID or historical revision lookup requires a read contract from the Document Control owner.

## Handoff to NB085

After the Bootstrap reaches main, pull main and set the local machine role to `paperless` with `ownedModules: ["paperless"]`. Create a branch such as `paperless/feature/form-designer`. NB085 owns forms, versioned schemas, submissions, validation, project APIs and migrations under `projects/paperless/`. Document Control retains ownership of controlled documents, their revisions and files.

Run `tools/scripts/check-machine-boundaries.ps1 -Module paperless`, `tools/scripts/test-project-bootstrap.ps1 -Project paperless` and `tools/scripts/verify-center.ps1 -Module paperless` before opening the feature PR.
