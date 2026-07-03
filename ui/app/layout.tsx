import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "zkRemit Guard",
  description: "Proof-gated Stellar escrow demo control panel",
};

export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
