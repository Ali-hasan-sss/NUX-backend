import { Prisma, PrismaClient } from '@prisma/client';

type Db = PrismaClient | Prisma.TransactionClient;

const SEQUENCE_WIDTH = 4;

/** INV-DD-MM-YY in Europe/Berlin, e.g. INV-23-10-26 */
export function invoiceNumberPrefix(date: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Berlin',
    day: '2-digit',
    month: '2-digit',
    year: '2-digit',
  }).formatToParts(date);
  const pick = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((part) => part.type === type)?.value ?? '00';
  return `INV-${pick('day')}-${pick('month')}-${pick('year')}`;
}

export function formatSequentialInvoiceNumber(date: Date, sequence: number): string {
  const seq = String(Math.max(0, sequence)).padStart(SEQUENCE_WIDTH, '0');
  return `${invoiceNumberPrefix(date)}-${seq}`;
}

/** Next number for the given day. Safe under concurrent creates. */
export async function allocateInvoiceNumber(
  db: Db,
  date: Date = new Date(),
): Promise<string> {
  const prefix = invoiceNumberPrefix(date);
  const rows = await db.$queryRaw<Array<{ lastSeq: number }>>`
    INSERT INTO "InvoiceNumberCounter" ("dayKey", "lastSeq")
    VALUES (${prefix}, 1)
    ON CONFLICT ("dayKey")
    DO UPDATE SET "lastSeq" = "InvoiceNumberCounter"."lastSeq" + 1
    RETURNING "lastSeq"
  `;
  const lastSeq = Number(rows[0]?.lastSeq ?? 1);
  return formatSequentialInvoiceNumber(date, lastSeq);
}

/**
 * Reuse the number already stored for this Stripe/manual id.
 * Allocate a new one only when the invoice does not exist yet.
 */
export async function resolveInvoiceNumber(
  db: PrismaClient,
  stripeInvoiceId: string | null | undefined,
  date: Date = new Date(),
): Promise<{ invoiceNumber: string; isNew: boolean }> {
  if (stripeInvoiceId) {
    const existing = await db.invoice.findUnique({
      where: { stripeInvoiceId },
      select: { invoiceNumber: true },
    });
    if (existing?.invoiceNumber) {
      return { invoiceNumber: existing.invoiceNumber, isNew: false };
    }
  }
  return {
    invoiceNumber: await allocateInvoiceNumber(db, date),
    isNew: true,
  };
}
