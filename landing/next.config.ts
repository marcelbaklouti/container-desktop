import { networkInterfaces } from "node:os";
import type { NextConfig } from "next";

/** This Mac’s own addresses, so a phone on the same network gets the scripts of `next dev` too. Production ignores this. */
const ownAddresses = Object.values(networkInterfaces())
  .flat()
  .flatMap((entry) => (entry && entry.family === "IPv4" && !entry.internal ? [entry.address] : []));

const nextConfig: NextConfig = {
  allowedDevOrigins: ownAddresses,
  images: {
    // Screenshots are text-heavy; allow a higher quality than the default 75.
    qualities: [75, 90],
  },
};

export default nextConfig;
