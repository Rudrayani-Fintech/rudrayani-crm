-- Up Migration

-- TOS (total outstanding) arrives in lender files as an unmapped `tos` column,
-- which the importer already keeps in custom_fields. Derive the column from it
-- so existing rows, re-imports and rollbacks all stay correct with no importer
-- changes. Anything non-numeric becomes NULL rather than failing the import.
ALTER TABLE customers ADD COLUMN tos NUMERIC GENERATED ALWAYS AS (
  CASE
    WHEN regexp_replace(COALESCE(custom_fields->>'tos', custom_fields->>'TOS', custom_fields->>'Tos', ''), '[,[:space:]₹]', '', 'g')
         ~ '^-?[0-9]+(\.[0-9]+)?$'
    THEN regexp_replace(COALESCE(custom_fields->>'tos', custom_fields->>'TOS', custom_fields->>'Tos'), '[,[:space:]₹]', '', 'g')::numeric
  END
) STORED;

-- Numbers and addresses agents learn in the field. Kept apart from the
-- lender's own mobile_number/address so neither side overwrites the other.
CREATE TABLE customer_contacts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('mobile', 'address')),
    value TEXT NOT NULL,
    added_by UUID NOT NULL REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (customer_id, kind, value)
);

-- Down Migration
DROP TABLE IF EXISTS customer_contacts;
ALTER TABLE customers DROP COLUMN IF EXISTS tos;
