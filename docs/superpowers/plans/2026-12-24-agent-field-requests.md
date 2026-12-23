# Agent field requests Implementation Plan

> Native execution (superpowers:executing-plans). Spec: ../specs/2026-12-24-agent-field-requests-design.md

**Goal:** items 1-5 of the spec. **Stack:** Express+pg+vitest, React+antd, Flutter+riverpod.

## Global Constraints
- No commit, push, deploy, or production write without the user's yes.
- Lender columns are never overwritten by agents.

## Review Focus
- TOS with commas/blank/text -> number or "—", import never fails.
- Contact for a customer not assigned to the agent -> 404.
- Phone typed as "+91 98765 43210" -> stored 9876543210; 5 digits -> 400.
- Loading standard codes twice -> 409, no duplicates.
- Old cached mobile data without contacts/companies -> still opens.

## Tasks
1. Backend migration 1790300000000: `customers.tos` generated column; `customer_contacts(id, customer_id, kind mobile|address, value, added_by, created_at)`.
2. Backend API: `tos` + `contacts` on /worklist, /worklist/:id, /customers/:id; multi `company_id`;
   filter-options `companies:{id,name}[]`; `q` also matches numbers;
   POST /customers/:id/contacts, DELETE /customers/:id/contacts/:contactId;
   POST /dispositions/load-standard. Test: backend/test/field-requests.test.ts (write first).
3. Web: company filter, POS/TOS columns, contacts section in CustomerDetailDrawer,
   grouped trail-code dropdown in LogCallModal, load button on DispositionsPage.
4. Mobile: AmountsStrip, company/branch dropdown pills, contacts (add/remove/call/navigate, offline add),
   trail-code dropdown sheet. Tests in mobile/test.
5. Verify: backend test + typecheck + lint, web build, flutter analyze + test.
