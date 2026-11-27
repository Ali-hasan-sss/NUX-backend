import { Prisma, PrismaClient } from '@prisma/client';

type Db = PrismaClient | Prisma.TransactionClient;

const SEQUENCE_WIDTH = 4;

/**
 * INV-01-MM-YY in Europe/Berlin from the billing period, e.g. INV-01-11-26.
 * The day is always 01 so every invoice in that month shares one sequence.
 */
export function invoiceNumberPrefix(date: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Berlin',
    month: '2-digit',
    year: '2-digit',
  }).formatToParts(date);
  const pick = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((part) => part.type === type)?.value ?? '00';
  return `INV-01-${pick('month')}-${pick('year')}`;
}

export function formatSequentialInvoiceNumber(date: Date, sequence: number): string {
  const seq = String(Math.max(0, sequence)).padStart(SEQUENCE_WIDTH, '0');
  return `${invoiceNumberPrefix(date)}-${seq}`;
}

function readCounterSequence(row: Record<string, unknown> | undefined): number {
  if (!row) {
    throw new Error('Invoice number counter returned no row');
  }
  const entry = Object.entries(row).find(([key]) => key.toLowerCase() === 'lastseq');
  const sequence = Number(entry?.[1]);
  if (!Number.isInteger(sequence) || sequence < 1) {
    throw new Error('Invoice number counter returned an invalid sequence');
  }
  return sequence;
}

async function nextMonthlySequence(db: Db, prefix: string): Promise<number> {
  const rows = await db.$queryRaw<Array<Record<string, unknown>>>`
    INSERT INTO "InvoiceNumberCounter" ("dayKey", "lastSeq")
    VALUES (${prefix}, 1)
    ON CONFLICT ("dayKey")
    DO UPDATE SET "lastSeq" = "InvoiceNumberCounter"."lastSeq" + 1
    RETURNING "lastSeq"
  `;
  return readCounterSequence(rows[0]);
}

/**
 * Next unused number for the billing month.
 * The sequence is global, so two restaurants never receive the same number.
 * Never falls back to 0001 when the counter row cannot be read, and skips a
 * sequence that is already stored on another invoice.
 */
export async function allocateInvoiceNumber(
  db: Db,
  date: Date = new Date(),
): Promise<string> {
  const prefix = invoiceNumberPrefix(date);
  for (let attempt = 0; attempt < 25; attempt += 1) {
    const sequence = await nextMonthlySequence(db, prefix);
    const invoiceNumber = formatSequentialInvoiceNumber(date, sequence);
    const taken = await db.invoice.findUnique({
      where: { invoiceNumber },
      select: { id: true },
    });
    if (!taken) return invoiceNumber;
  }
  throw new Error('Could not allocate a unique invoice number');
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
