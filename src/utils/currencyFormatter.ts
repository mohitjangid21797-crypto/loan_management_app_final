export const IndianCurrencyFormatter = {
  format(amount: number, includeSymbol = true, decimalDigits = 2): string {
    const isNegative = amount < 0;
    const absAmount = Math.abs(amount);
    const fixed = absAmount.toFixed(decimalDigits);
    const [wholePart, decimalPart] = fixed.split('.');

    let groupedWhole: string;
    if (wholePart.length <= 3) {
      groupedWhole = wholePart;
    } else {
      const lastThree = wholePart.slice(-3);
      const remaining = wholePart.slice(0, -3);
      const pairs: string[] = [];
      let idx = remaining.length;
      while (idx > 0) {
        const start = Math.max(0, idx - 2);
        pairs.unshift(remaining.slice(start, idx));
        idx = start;
      }
      groupedWhole = `${pairs.join(',')},${lastThree}`;
    }

    const prefix = `${isNegative ? '-' : ''}${includeSymbol ? '₹' : ''}`;
    if (decimalDigits === 0) {
      return `${prefix}${groupedWhole}`;
    }
    return `${prefix}${groupedWhole}.${decimalPart}`;
  },

  formatPaise(paise: number, includeSymbol = true, decimalDigits = 2): string {
    return IndianCurrencyFormatter.format(paise / 100, includeSymbol, decimalDigits);
  },
};
