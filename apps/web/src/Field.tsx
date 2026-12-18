import { useId } from 'react';

// Emails, passwords, numbers and phone numbers always read left to right.
const ltrTypes = ['email', 'password', 'number', 'tel'];

/** A labelled text input. */
export function Field({
  label,
  value,
  onChange,
  type = 'text',
  required = false,
  step,
  ltr = false,
  maxLength,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  type?: string;
  required?: boolean;
  /** For numbers: "0.01" allows fils. */
  step?: string;
  /** Keep the box left-to-right in an Arabic page: references, codes, licence numbers. */
  ltr?: boolean;
  /** The longest text the database accepts. The box stops typing there. */
  maxLength?: number;
}) {
  const id = useId();
  const leftToRight = ltr || ltrTypes.includes(type);
  return (
    <>
      <label htmlFor={id}>{label}</label>
      <input
        id={id}
        type={type}
        value={value}
        required={required}
        step={step}
        maxLength={maxLength}
        dir={leftToRight ? 'ltr' : undefined}
        onChange={(event) => onChange(event.target.value)}
      />
    </>
  );
}
