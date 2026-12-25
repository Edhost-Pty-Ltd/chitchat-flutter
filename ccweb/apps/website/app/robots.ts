import type { MetadataRoute } from "next";
import { urls } from "@chitchat/config";

export default function robots(): MetadataRoute.Robots {
  return { rules: { userAgent: "*", allow: "/" }, sitemap: `${urls.website}/sitemap.xml` };
}
