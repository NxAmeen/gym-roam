/** An amount in dirhams, as "AED 1,234.50". */
export const aed = (amount: number) =>
  `AED ${amount.toLocaleString('en-GB', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

/** A change to an amount, as "+AED 25.00" or "-AED 25.00". */
export const signedAed = (amount: number) => `${amount < 0 ? '-' : '+'}${aed(Math.abs(amount))}`;
