import Link from "next/link";

export default function NotFound() {
  return (
    <section className="mx-auto max-w-xl px-5 py-32 text-center">
      <h1 className="text-3xl font-semibold text-white">Page not found</h1>
      <Link href="/" className="mt-6 inline-block text-accent-300 hover:text-white">Back to ChitChat</Link>
    </section>
  );
}
