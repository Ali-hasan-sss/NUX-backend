-- Number invoices by the billing month (INV-01-MM-YY) and a global sequence,
-- so the number matches the period and two restaurants never share one.

DROP INDEX IF EXISTS "Invoice_invoiceNumber_key";

UPDATE "Invoice" SET "invoiceNumber" = 'TMP-' || id;

WITH ranked AS (
  SELECT
    id,
    to_char(
      (COALESCE("periodStart", "createdAt") AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Berlin',
      'MM-YY'
    ) AS month_key,
    row_number() OVER (
      PARTITION BY to_char(
        (COALESCE("periodStart", "createdAt") AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Berlin',
        'YYYY-MM'
      )
      ORDER BY COALESCE("periodStart", "createdAt") ASC, "createdAt" ASC, id ASC
    ) AS seq
  FROM "Invoice"
)
UPDATE "Invoice" AS i
SET "invoiceNumber" = 'INV-01-' || ranked.month_key || '-' || lpad(ranked.seq::text, 4, '0')
FROM ranked
WHERE i.id = ranked.id;

CREATE UNIQUE INDEX "Invoice_invoiceNumber_key" ON "Invoice"("invoiceNumber");

DELETE FROM "InvoiceNumberCounter";

INSERT INTO "InvoiceNumberCounter" ("dayKey", "lastSeq")
SELECT
  regexp_replace("invoiceNumber", '-[0-9]+$', ''),
  MAX(CAST(substring("invoiceNumber" from '-([0-9]+)$') AS INTEGER))
FROM "Invoice"
WHERE "invoiceNumber" ~ '^INV-01-[0-9]{2}-[0-9]{2}-[0-9]+$'
GROUP BY regexp_replace("invoiceNumber", '-[0-9]+$', '');
