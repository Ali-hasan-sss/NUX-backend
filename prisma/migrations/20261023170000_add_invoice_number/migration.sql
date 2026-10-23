-- Human-readable subscription invoice numbers: INV-DD-MM-YY-0001
ALTER TABLE "Invoice" ADD COLUMN "invoiceNumber" TEXT;

WITH numbered AS (
  SELECT
    id,
    'INV-' || to_char(("createdAt" AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Berlin', 'DD-MM-YY') || '-' ||
    lpad(
      row_number() OVER (
        PARTITION BY to_char(("createdAt" AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Berlin', 'YYYY-MM-DD')
        ORDER BY "createdAt" ASC, id ASC
      )::text,
      4,
      '0'
    ) AS num
  FROM "Invoice"
)
UPDATE "Invoice" AS i
SET "invoiceNumber" = numbered.num
FROM numbered
WHERE i.id = numbered.id;

ALTER TABLE "Invoice" ALTER COLUMN "invoiceNumber" SET NOT NULL;

CREATE UNIQUE INDEX "Invoice_invoiceNumber_key" ON "Invoice"("invoiceNumber");

CREATE TABLE "InvoiceNumberCounter" (
    "dayKey" TEXT NOT NULL,
    "lastSeq" INTEGER NOT NULL DEFAULT 0,
    CONSTRAINT "InvoiceNumberCounter_pkey" PRIMARY KEY ("dayKey")
);

INSERT INTO "InvoiceNumberCounter" ("dayKey", "lastSeq")
SELECT
  regexp_replace("invoiceNumber", '-[0-9]+$', ''),
  MAX(CAST(substring("invoiceNumber" from '-([0-9]+)$') AS INTEGER))
FROM "Invoice"
GROUP BY regexp_replace("invoiceNumber", '-[0-9]+$', '');
