import { marks } from "@/lib/marks";
import { services, type ServiceId } from "@/lib/stack";

const paints = new Map(services.map((service) => [service.id, service.paint]));

export function Mark({ id, className = "size-7" }: { id: ServiceId; className?: string }) {
  return (
    <span className={`grid shrink-0 place-items-center rounded-[5px] ${className}`} style={{ backgroundColor: paints.get(id) }}>
      <svg viewBox="0 0 24 24" aria-hidden className="size-[62%] fill-white">
        <path d={marks[id]} fillRule="evenodd" />
      </svg>
    </span>
  );
}
