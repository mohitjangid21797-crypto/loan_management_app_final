const MOBILE_REGEX = /^[6-9]\d{9}$/;
const EMAIL_REGEX = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;

export const LoginValidators = {
  validateName(value: string): 'required' | null {
    return value.trim().length === 0 ? 'required' : null;
  },

  validateMobile(value: string): 'invalid' | null {
    return MOBILE_REGEX.test(value.trim()) ? null : 'invalid';
  },

  validateEmail(value: string, required = false): 'invalid' | null {
    const trimmed = value.trim();
    if (trimmed.length === 0) {
      return required ? 'invalid' : null;
    }
    return EMAIL_REGEX.test(trimmed) ? null : 'invalid';
  },

  isFormValid(name: string, mobile: string, email = ''): boolean {
    return (
      LoginValidators.validateName(name) === null &&
      LoginValidators.validateMobile(mobile) === null &&
      LoginValidators.validateEmail(email) === null
    );
  },
};

export const LoanValidators = {
  validateLocation(value: string): 'required' | null {
    return value.trim().length === 0 ? 'required' : null;
  },

  parsePrincipalPaise(value: string): number | null {
    const cleaned = value.trim().replaceAll(',', '');
    if (!cleaned) return null;
    const parsed = Number(cleaned);
    if (!Number.isFinite(parsed) || parsed <= 0) return null;
    const paise = Math.round(parsed * 100);
    return paise > 0 ? paise : null;
  },

  validatePrincipalText(value: string): 'invalid' | null {
    return LoanValidators.parsePrincipalPaise(value) === null ? 'invalid' : null;
  },

  parseRatePercent(value: string): number | null {
    const cleaned = value.trim();
    if (!cleaned) return null;
    const parsed = Number(cleaned);
    if (!Number.isFinite(parsed) || parsed < 0 || parsed > 100) return null;
    return parsed;
  },

  validateRateText(value: string): 'invalid' | null {
    return LoanValidators.parseRatePercent(value) === null ? 'invalid' : null;
  },

  parseTenureMonths(value: string): number | null {
    const cleaned = value.trim();
    if (!/^\d+$/.test(cleaned)) return null;
    const parsed = Number.parseInt(cleaned, 10);
    if (!Number.isFinite(parsed) || parsed < 1 || parsed > 600) return null;
    return parsed;
  },

  validateTenureText(value: string): 'invalid' | null {
    return LoanValidators.parseTenureMonths(value) === null ? 'invalid' : null;
  },
};
