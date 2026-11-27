-- Give every invoice its own number. Keep the earliest row when a number was reused,
-- and assign the later copies the next free sequence for their issue day.

DROP INDEX IF EXISTS "Invoice_invoiceNumber_key";

WITH ranked AS (
  SELECT
    id,
    "createdAt",
    row_number() OVER (
      PARTITION BY "invoiceNumber"
      ORDER BY "createdAt" ASC, id ASC
    ) AS dup_rank
  FROM "Invoice"
),
extras AS (
  SELECT id, "createdAt"
  FROM ranked
  WHERE dup_rank > 1
),
parked AS (
  UPDATE "Invoice" AS i
  SET "invoiceNumber" = 'TMP-' || i.id
  FROM extras
  WHERE i.id = extras.id
  RETURNING i.id, i."createdAt"
),
day_max AS (
  SELECT
    regexp_replace("invoiceNumber", '-[0-9]+$', '') AS prefix,
    MAX(CAST(substring("invoiceNumber" from '-([0-9]+)$') AS INTEGER)) AS max_seq
  FROM "Invoice"
  WHERE "invoiceNumber" ~ '^INV-[0-9]{2}-[0-9]{2}-[0-9]{2}-[0-9]+$'
  GROUP BY regexp_replace("invoiceNumber", '-[0-9]+$', '')
),
renumbered AS (
  SELECT
    p.id,
    'INV-' || to_char((p."createdAt" AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Berlin', 'DD-MM-YY')
      || '-' || lpad(
        (
          COALESCE(d.max_seq, 0) + row_number() OVER (
            PARTITION BY to_char((p."createdAt" AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Berlin', 'YYYY-MM-DD')
            ORDER BY p."createdAt" ASC, p.id ASC
          )
        )::text,
        4,
        '0'
      ) AS num
  FROM parked p
  LEFT JOIN day_max d
    ON d.prefix = 'INV-' || to_char((p."createdAt" AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Berlin', 'DD-MM-YY')
)
UPDATE "Invoice" AS i
SET "invoiceNumber" = renumbered.num
FROM renumbered
WHERE i.id = renumbered.id;

CREATE UNIQUE INDEX "Invoice_invoiceNumber_key" ON "Invoice"("invoiceNumber");

INSERT INTO "InvoiceNumberCounter" ("dayKey", "lastSeq")
SELECT
  regexp_replace("invoiceNumber", '-[0-9]+$', ''),
  MAX(CAST(substring("invoiceNumber" from '-([0-9]+)$') AS INTEGER))
FROM "Invoice"
WHERE "invoiceNumber" ~ '^INV-[0-9]{2}-[0-9]{2}-[0-9]{2}-[0-9]+$'
GROUP BY regexp_replace("invoiceNumber", '-[0-9]+$', '')
ON CONFLICT ("dayKey")
DO UPDATE SET "lastSeq" = GREATEST("InvoiceNumberCounter"."lastSeq", EXCLUDED."lastSeq");
