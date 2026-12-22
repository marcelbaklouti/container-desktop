export function HeroGlow() {
  return (
    <div
      aria-hidden
      className="hero-glow pointer-events-none absolute left-1/2 top-[-12%] -z-10 h-[520px] w-[860px] max-w-[130vw] -translate-x-1/2 rounded-full"
      style={{
        background:
          "radial-gradient(50% 50% at 50% 50%, rgba(10,132,255,0.22), rgba(10,132,255,0) 70%)",
        filter: "blur(44px)",
      }}
    />
  );
}
