import { EmiCalculationResult, EmiScheduleItem, LoanType } from '../types/loan';
import { LoanDateUtils } from './dateUtils';

export interface EmiCalculateParams {
  principalPaise: number;
  monthlyRatePercent: number;
  tenureMonths: number;
  loanType: LoanType;
  startDate: Date | string;
  loanId?: string;
}

export const EmiCalculator = {
  calculate({
    principalPaise,
    monthlyRatePercent,
    tenureMonths,
    loanType,
    startDate,
    loanId = 'preview',
  }: EmiCalculateParams): EmiCalculationResult {
    if (principalPaise <= 0) {
      throw new Error('Principal must be greater than 0');
    }
    if (monthlyRatePercent < 0 || monthlyRatePercent > 100) {
      throw new Error('Monthly rate must be between 0 and 100');
    }
    if (tenureMonths < 1 || tenureMonths > 600) {
      throw new Error('Tenure must be between 1 and 600 months');
    }

    const utcStart = LoanDateUtils.toUtcMidnight(startDate);
    const r = monthlyRatePercent / 100.0;

    if (loanType === LoanType.simple || r === 0) {
      const totalInterest = r === 0 ? 0 : Math.round(principalPaise * r * tenureMonths);
      const totalPayable = principalPaise + totalInterest;
      const basePrincipal = Math.trunc(principalPaise / tenureMonths);
      const baseInterest = Math.trunc(totalInterest / tenureMonths);
      let remainingPrincipal = principalPaise;
      const schedule: EmiScheduleItem[] = [];

      for (let i = 1; i <= tenureMonths; i++) {
        const isLast = i === tenureMonths;
        const principalPart = isLast ? remainingPrincipal : basePrincipal;
        const interestPart = isLast
          ? totalInterest - baseInterest * (tenureMonths - 1)
          : baseInterest;
        const emi = principalPart + interestPart;
        remainingPrincipal -= principalPart;
        if (remainingPrincipal < 0) remainingPrincipal = 0;

        schedule.push({
          id: `${loanId}_emi_${i}`,
          loanId,
          installmentNo: i,
          dueDate: LoanDateUtils.addMonthsClamped(utcStart, i).toISOString(),
          emiPaise: emi,
          principalPartPaise: principalPart,
          interestPartPaise: interestPart,
          remainingBalancePaise: remainingPrincipal,
          isPaid: false,
          paidDate: null,
        });
      }

      return {
        monthlyEmiPaise: schedule[0].emiPaise,
        totalInterestPaise: totalInterest,
        totalPayablePaise: totalPayable,
        schedule,
      };
    }

    // Compound reducing-balance EMI:
    // EMI = P * r * (1 + r)^n / ((1 + r)^n - 1)
    const factor = Math.pow(1.0 + r, tenureMonths);
    const rawEmi = !Number.isFinite(factor)
      ? principalPaise * r
      : (principalPaise * r * factor) / (factor - 1.0);
    const baseEmi = Math.max(1, Math.round(rawEmi));

    let balance = principalPaise;
    let totalPayable = 0;
    const schedule: EmiScheduleItem[] = [];

    for (let i = 1; i <= tenureMonths; i++) {
      const isLast = i === tenureMonths;
      const interestPart = Math.round(balance * r);
      let principalPart: number;
      let emi: number;

      if (isLast) {
        principalPart = balance;
        emi = principalPart + interestPart;
      } else {
        principalPart = baseEmi - interestPart;
        if (principalPart > balance) {
          principalPart = balance;
          emi = principalPart + interestPart;
        } else if (principalPart < 0) {
          principalPart = 0;
          emi = interestPart;
        } else {
          emi = baseEmi;
        }
      }

      balance -= principalPart;
      if (balance < 0) balance = 0;
      totalPayable += emi;

      schedule.push({
        id: `${loanId}_emi_${i}`,
        loanId,
        installmentNo: i,
        dueDate: LoanDateUtils.addMonthsClamped(utcStart, i).toISOString(),
        emiPaise: emi,
        principalPartPaise: principalPart,
        interestPartPaise: interestPart,
        remainingBalancePaise: balance,
        isPaid: false,
        paidDate: null,
      });
    }

    return {
      monthlyEmiPaise: baseEmi,
      totalInterestPaise: totalPayable - principalPaise,
      totalPayablePaise: totalPayable,
      schedule,
    };
  },
};
