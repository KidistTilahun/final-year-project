/** Max ETB amount allowed in the system (≈ 99.99 million birr). */
const MAX_MONEY_ETB = 99_999_999.99;

/** Values above this in UI/API usually indicate corrupt balance data. */
const SUSPICIOUS_BALANCE_ETB = 5_000_000;

function parseMoney(value) {
  if (value === null || value === undefined || value === '') return null;
  const n = typeof value === 'number' ? value : Number(String(value).replace(/,/g, '').trim());
  if (!Number.isFinite(n)) return null;
  return n;
}

function clampMoney(value, { min = 0, max = MAX_MONEY_ETB } = {}) {
  const n = parseMoney(value);
  if (n === null) return min;
  return Math.min(max, Math.max(min, n));
}

function roundMoney(value) {
  return Number(clampMoney(value).toFixed(2));
}

/**
 * Validate a monetary input at API boundaries.
 * @returns {{ ok: true, value: number } | { ok: false, error: string }}
 */
function validateMoneyInput(value, { fieldName = 'amount', allowZero = false, max = MAX_MONEY_ETB } = {}) {
  const parsed = parseMoney(value);
  if (parsed === null) {
    return { ok: false, error: `${fieldName} must be a valid number` };
  }
  if (!allowZero && parsed <= 0) {
    return { ok: false, error: `${fieldName} must be greater than zero` };
  }
  if (allowZero && parsed < 0) {
    return { ok: false, error: `${fieldName} cannot be negative` };
  }
  if (parsed > max) {
    return { ok: false, error: `${fieldName} cannot exceed ${max.toLocaleString('en-ET')} ETB` };
  }
  return { ok: true, value: roundMoney(parsed) };
}

/** Safe balance display: never negative, never absurdly large. */
function safeBalance(value) {
  return roundMoney(value);
}

/** totalPaid = max(0, initial - balance), guarded against corrupt rows. */
function computeTotalPaid(initialAmount, currentBalance) {
  const initial = safeBalance(initialAmount);
  const balance = safeBalance(currentBalance);
  const paid = initial - balance;
  if (!Number.isFinite(paid) || paid < 0 || paid > MAX_MONEY_ETB) {
    return Math.max(0, Math.min(initial, MAX_MONEY_ETB));
  }
  return roundMoney(paid);
}

module.exports = {
  MAX_MONEY_ETB,
  SUSPICIOUS_BALANCE_ETB,
  parseMoney,
  clampMoney,
  roundMoney,
  validateMoneyInput,
  safeBalance,
  computeTotalPaid,
};
