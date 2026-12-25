import type { MetadataRoute } from "next";
import { urls } from "@chitchat/config";

export default function sitemap(): MetadataRoute.Sitemap {
  return ["", "/business", "/meetings", "/download", "/pricing", "/support", "/privacy", "/terms"].map((p) => ({ url: `${urls.website}${p}` }));
}
