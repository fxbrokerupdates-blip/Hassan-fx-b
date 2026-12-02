import type { MetadataRoute } from "next";
import { env } from "@/lib/env";
import {allowIndexing} from "@/lib/seo-rules";

export default function robots(): MetadataRoute.Robots {
  const indexable=allowIndexing(env.appEnv,process.env.VERCEL_ENV);
  return {
    rules: indexable
      ? [{ userAgent: "*", allow: "/", disallow: ["/admin", "/dashboard", "/api", "/auth", "/login", "/signup", "/search", "/forgot-password", "/reset-password", "/verify-email", "/account-suspended", "/setup-required", "/maintenance"] }]
      : [{ userAgent: "*", disallow: "/" }],
    sitemap: indexable?[`${env.siteUrl}/sitemap.xml`, `${env.siteUrl}/news-sitemap.xml`]:undefined,
  };
}
