import type { NextConfig } from "next";

const supabaseHost = (() => {
  try {
    return process.env.NEXT_PUBLIC_SUPABASE_URL ? new URL(process.env.NEXT_PUBLIC_SUPABASE_URL).hostname : undefined;
  } catch {
    return undefined;
  }
})();

const nonIndexableDeployment=process.env.VERCEL_ENV!==undefined&&process.env.VERCEL_ENV!=="production";
const securityHeaders = [
  ...(nonIndexableDeployment?[{key:"X-Robots-Tag",value:"noindex, nofollow"}]:[]),
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "SAMEORIGIN" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=(), interest-cohort=()" },
  { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains; preload" },
];

const nextConfig: NextConfig = {
  poweredByHeader: false,
  reactStrictMode: true,
  images: {
    formats: ["image/avif", "image/webp"],
    remotePatterns: supabaseHost ? [{ protocol: "https", hostname: supabaseHost, pathname: "/storage/v1/object/public/**" }] : [],
  },
  async redirects() {
    return [{ source: "/pages", destination: "/", permanent: false }, { source: "/pages/:path*", destination: "/", permanent: false }];
  },
  async headers() {
    return [
      { source: "/:path*", headers: securityHeaders },
      { source: "/(admin|dashboard)/:path*", headers: [{ key: "X-Robots-Tag", value: "noindex, nofollow" }, { key: "Cache-Control", value: "private, no-store" }] },
      { source: "/market-quotes", headers: [{key:"Content-Security-Policy",value:"frame-src 'self' https://www.tradingview-widget.com; object-src 'none'; base-uri 'self'"}] },
      { source: "/dashboard/market-watch", headers: [{key:"Content-Security-Policy",value:"frame-src 'self' https://www.tradingview-widget.com; object-src 'none'; base-uri 'self'"}] },
      { source: "/widgets/advanced-chart.html", headers: [{key:"Content-Security-Policy",value:"default-src 'none'; script-src 'self' https://s3.tradingview.com; style-src 'unsafe-inline'; frame-src https://*.tradingview.com https://*.tradingview-widget.com; base-uri 'none'; form-action 'none'"}] },
      { source: "/sw.js", headers: [{ key: "Cache-Control", value: "no-cache" }, { key: "Service-Worker-Allowed", value: "/" }] },
    ];
  },
};

export default nextConfig;
