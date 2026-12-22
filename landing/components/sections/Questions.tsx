import { Button } from "@/components/Button";
import { faq, site } from "@/lib/content";

export function Questions() {
  return (
    <section id="questions" className="py-20 lg:py-28">
      <div className="wrap grid gap-8 lg:grid-cols-[1fr_1.7fr] lg:gap-16">
        <div className="lg:sticky lg:top-28 lg:self-start">
          <h2 className="max-w-[12ch]">{faq.title}</h2>
          <p className="mt-6 text-soft max-lg:hidden">{faq.ask}</p>
          <Button href={site.issues} look="secondary" className="mt-3 inline-flex max-lg:hidden">
            Ask it on GitHub
          </Button>
        </div>
        <div>
          {faq.items.map((item, index) => (
            <details key={item.question} open={index === 0} className="question group border-b border-line">
              <summary className="flex min-h-16 cursor-pointer list-none items-center gap-6 py-4 text-[1.0625rem] font-semibold leading-snug lg:min-h-19 lg:text-[1.375rem]">
                {item.question}
                <svg viewBox="0 0 16 16" aria-hidden className="ml-auto size-4 shrink-0 stroke-current stroke-2 transition-transform duration-250 ease-apple group-open:rotate-45">
                  <path d="M8 1v14M1 8h14" />
                </svg>
              </summary>
              <p className="max-w-[60ch] pb-7 pr-10 text-soft lg:text-lg">{item.answer}</p>
            </details>
          ))}
          <p className="mt-8 lg:hidden">
            <span className="text-soft">{faq.ask}</span>{" "}
            <a href={site.issues} className="underlined">
              Ask it on GitHub
            </a>
          </p>
        </div>
      </div>
    </section>
  );
}
