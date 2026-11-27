-- Historical invoices were showing the subscription's current window.
-- A period that does not contain the invoice creation time is replaced
-- with a window that starts when the invoice was issued.

UPDATE "Invoice" AS i
SET
  "periodStart" = i."createdAt",
  "periodEnd" = i."createdAt" + CASE
    WHEN s."billingCycle" = 'annual' THEN INTERVAL '365 days'
    ELSE INTERVAL '30 days'
  END
FROM "Subscription" AS s
WHERE i."subscriptionId" = s."id"
  AND (
    i."periodStart" IS NULL
    OR i."periodEnd" IS NULL
    OR i."createdAt" < i."periodStart"
    OR i."createdAt" > i."periodEnd"
  );

UPDATE "Invoice"
SET
  "periodStart" = "createdAt",
  "periodEnd" = "createdAt" + INTERVAL '30 days'
WHERE "subscriptionId" IS NULL
  AND (
    "periodStart" IS NULL
    OR "periodEnd" IS NULL
    OR "createdAt" < "periodStart"
    OR "createdAt" > "periodEnd"
  );
