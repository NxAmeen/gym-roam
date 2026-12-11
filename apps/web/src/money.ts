/** An amount in dirhams, as "AED 1,234.50". */
export const aed = (amount: number) =>
  `AED ${amount.toLocaleString('en-GB', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
