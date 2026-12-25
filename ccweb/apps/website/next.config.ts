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
  // www.mychitchat.co.za → mychitchat.co.za (also set the redirect in Vercel → Domains).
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
    return [{ source: "/:path*", headers: securityHeaders }];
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
