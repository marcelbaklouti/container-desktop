/**
 * Numbered steps that fill up as the scene plays them. A phone shows the text of the current step only;
 * all texts lie in one grid cell, so the height stays the same.
 */
export function Steps({ steps, current }: { steps: { title: string; body: string }[]; current: number }) {
  const shown = Math.max(0, current);
  return (
    <>
      <ol className="mt-4 space-y-1 lg:mt-8 lg:space-y-5">
        {steps.map((step, index) => (
          <li key={step.title} className={`step grid grid-cols-[2.25rem_1fr] items-start lg:grid-cols-[2.5rem_1fr] still:opacity-100 ${index <= current ? "opacity-100" : "opacity-90"}`}>
            <span
              className={`grid size-6 place-items-center rounded-full border border-ink text-sm font-semibold tabular-nums transition-colors duration-200 lg:mt-0.5 lg:size-7 still:bg-ink still:text-ground ${index <= current ? "bg-ink text-ground" : "text-ink"}`}
            >
              {index + 1}
            </span>
            <div>
              <h3 className="font-semibold leading-6 lg:text-xl lg:leading-8">{step.title}</h3>
              <p className="hidden text-soft lg:block still:block">{step.body}</p>
            </div>
          </li>
        ))}
      </ol>
      <div className="mt-3 grid text-[0.9375rem] leading-snug text-soft lg:hidden still:hidden">
        {steps.map((step, index) => (
          <p key={step.title} aria-hidden={index !== shown} className={`step col-start-1 row-start-1 ${index === shown ? "opacity-100" : "opacity-0"}`}>
            {step.body}
          </p>
        ))}
      </div>
    </>
  );
}
