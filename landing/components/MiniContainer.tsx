import { marks } from "@/lib/marks";
import { services, type ServiceId } from "@/lib/stack";

const paints = new Map(services.map((service) => [service.id, service.paint]));
const ribs = Array.from({ length: 15 }, (_, index) => 12 + index * 12);

/** The front of a container from the 3D scene as a small drawing, with the same paint, mark, and lamp. */
export function MiniContainer({ id, isOn, className = "" }: { id: ServiceId; isOn: boolean; className?: string }) {
  return (
    <svg viewBox="0 0 200 92" aria-hidden className={`block w-full ${className}`}>
      <g className="transition-[filter] duration-300" style={{ filter: isOn ? "none" : "grayscale(1) brightness(0.85)" }}>
        <rect x="1" y="1" width="198" height="90" rx="3" fill={paints.get(id)} />
        {ribs.map((x) => (
          <path key={x} d={`M${x} 9h5v74h-5z`} fill="#000" fillOpacity="0.13" />
        ))}
        <path d="M1 8.500h198M1 83.500h198" stroke="#000" strokeOpacity="0.22" />
        <path d="M9 9 h1 v74 h-1zM190 9h1v74h-1z" fill="#000" fillOpacity="0.2" />
        <g transform="translate(18 20) scale(0.92)" fill="#fff">
          <path d={marks[id]} fillRule="evenodd" />
        </g>
        <text x="17" y="70" fill="#fff" fontSize="24" fontWeight="750" style={{ fontStretch: "112%", letterSpacing: "-0.02em" }}>
          {id}
        </text>
        {[[0, 0], [188, 0], [0, 82], [188, 82]].map(([x, y]) => (
          <rect key={`${x}-${y}`} x={x} y={y} width="12" height="10" rx="2" fill="#23282c" />
        ))}
      </g>
      <circle cx="176" cy="25" r="10" fill={isOn ? "#39e667" : "#000"} fillOpacity={isOn ? 0.35 : 0} className="transition-[fill-opacity] duration-300" />
      <circle cx="176" cy="25" r="5" fill={isOn ? "#5cf284" : "#5d6468"} className="transition-[fill] duration-300" />
    </svg>
  );
}
