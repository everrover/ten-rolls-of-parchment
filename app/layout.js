import { headers } from 'next/headers';
import './globals.css';

export const metadata = { title: 'ERs Log', description: 'A private, local journal with photos, stats and optional local AI.', applicationName: 'ERs Log', icons: { icon: '/favicon.svg' } };
export const viewport = { width: 'device-width', initialScale: 1, themeColor: '#101317' };

export default async function RootLayout({ children }) {
  const nonce = (await headers()).get('x-nonce');
  return <html lang="en" data-theme="dark" suppressHydrationWarning><head><script src="/theme-init.js" nonce={nonce} /></head><body>{children}</body></html>;
}
