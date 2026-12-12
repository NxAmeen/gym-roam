import { useId } from 'react';

/** A labelled text input. */
export function Field({
  label,
  value,
  onChange,
  type = 'text',
  required = false,
  step,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  type?: string;
  required?: boolean;
  /** For numbers: "0.01" allows fils. */
  step?: string;
}) {
  const id = useId();
  return (
    <>
      <label htmlFor={id}>{label}</label>
      <input
        id={id}
        type={type}
        value={value}
        required={required}
        step={step}
        onChange={(event) => onChange(event.target.value)}
      />
    </>
  );
}
