# Agent field requests (approved 2026-12-24)

Why: agents need EMI/POS/TOS at a glance, to narrow lists by company and branch,
to capture changed numbers/addresses, and to record trail codes (broken: production has 0 codes).

1. Mobile shows EMI, POS, TOS large on list and detail; Due smaller; missing = "—".
2. TOS is read from the lender file's `tos` column (kept in custom_fields).
3. Company and Branch filters on mobile and web agent screens.
4. Agents add a new mobile number/address (web + mobile), no approval. Stored beside the
   lender's original with who/when; re-import cannot erase it. The adder (or a manager) can remove it.
5. Trail codes: searchable dropdown grouped by category, from Trail Codes.xlsx.
   Mobile = field-visit codes; web = on-call or field visit.
   Admin button loads the standard codes when an agency has none.

Approaches for (4): overwrite customer columns (simple, loses lender record) vs a
separate customer_contacts table (chosen).
Non-goals: editing lender data, loading codes into production without a separate yes.
