import type { NextConfig } from "next";

const securityHeaders = [
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
];

const nextConfig: NextConfig = {
  experimental: {
    agentFeedback: true,
  },
  cacheComponents: true,
  partialPrefetching: true,
  // Shared workspace packages (TypeScript source).
  transpilePackages: ["@chitchat/config", "@chitchat/ui"],
  // www.mychitchat.co.za → mychitchat.co.za (Netlify: add www as a domain alias too).
  async redirects() {
    return [
      {
        source: "/:path*",
        has: [{ type: "host", value: "www.mychitchat.co.za" }],
        destination: "https://mychitchat.co.za/:path*",
        permanent: true,
      },
    ];
  },
  async headers() {
    return [
      { source: "/:path*", headers: securityHeaders },
      // iOS reads this file (no extension) for universal links: it must be JSON.
      {
        source: "/.well-known/apple-app-site-association",
        headers: [{ key: "Content-Type", value: "application/json" }],
      },
    ];
  },
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
