/** @type {import('next').NextConfig} */

// This value is added to the site when it's built. Without it, the live site would
// call the visitor's own computer, so stop the production build instead.
if (process.env.VERCEL_ENV === 'production') {
  const url = process.env.NEXT_PUBLIC_API_URL || '';
  if (!/^https:\/\/.+\/api\/v1$/.test(url)) {
    throw new Error('Set NEXT_PUBLIC_API_URL to the public backend URL: https://your-backend/api/v1');
  }
}

const nextConfig = {
  reactStrictMode: true,
};

module.exports = nextConfig;
