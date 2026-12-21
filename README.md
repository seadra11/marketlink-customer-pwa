# MarketLink

MarketLink has a local demo mode and an optional shared Supabase backend.

## Install the customer Android app

The customer app is an installable Progressive Web App (PWA) built from the same shopper catalog and order flow.

### Free hosting with GitHub Pages

1. Create a **public** GitHub repository for this project.
2. Upload all project files and folders (including the hidden `.github` folder) and push them to the `main` branch.
3. Open the repository's **Settings → Pages**, set the build source to **GitHub Actions**, and save.
4. Open the **Actions** tab and wait for **Deploy MarketLink customer PWA** to finish. Its deployment summary shows the public HTTPS address.
5. On Android, open `<deployment-address>/index.html?customer=1` in Chrome and sign in or create a shopper account.
6. Tap **Install app**, or use Chrome's menu → **Install app** / **Add to Home screen**.

The workflow in [`.github/workflows/deploy-pages.yml`](./.github/workflows/deploy-pages.yml) deploys each push to `main` automatically. Publishing to GitHub Pages requires a GitHub account and repository; it cannot be activated from this local folder alone.

The installed customer app only allows shopper accounts. It uses the shopper catalog, including its Ashvin/Ashwin vendor filter. The service worker caches the app shell; browsing, sign-in, and ordering still require an internet connection.

The Supabase URL and public anon key must be configured before deployment for cross-device accounts, products, and orders. With the current blank Supabase settings, the hosted app is only a local-browser demo; vendor listings on one device will not appear for customers on another device.

## Enable shared accounts and listings

1. Create a Supabase project.
2. In the Supabase SQL Editor, run all of [`supabase-schema.sql`](./supabase-schema.sql).
3. Open Project Settings → API and copy the project URL and the public anon/publishable key.
4. Put those two values in [`supabase-config.js`](./supabase-config.js):

   ```js
   window.MARKETLINK_SUPABASE = {
     url: "https://YOUR-PROJECT.supabase.co",
     anonKey: "YOUR_PUBLIC_ANON_KEY"
   };
   ```

   The anon/publishable key is intended for browser use. **Never put a service-role key in this file.**
5. Host this folder on an HTTPS static host (for example, GitHub Pages, Netlify, or Vercel). In Supabase Auth → URL Configuration, set the deployed app URL as the Site URL and add it to the allowed redirect URLs.
6. Open that same deployed URL on each device. Register Ashwin as a **Vendor** and Abhishek as a **Shopper** on the deployed app. Listings created by vendors are shared in the shopper catalog; new listings appear first. Existing local-demo accounts and products are not automatically copied into Supabase.

Prices are entered and displayed in Indian Rupees (INR). The shopper catalog currently shows in-stock products only from vendor accounts named Ashvin or Ashwin. Vendor dashboards include an on-page customer report with order totals, customer email, an Excel-compatible CSV download, and a print view. The report only includes customers who ordered from that vendor. Run the updated `supabase-schema.sql` to store customer emails on new shared orders; existing orders keep an empty email unless updated separately.

Supabase Auth handles passwords. Row Level Security restricts order visibility and vendor product publishing; order placement and status changes use database functions to keep inventory and order state consistent. Product and order changes are broadcast to connected app sessions using Supabase Realtime.

Without Supabase settings, the app runs in local demo mode. Local demo data is stored in the browser and is not shared across devices.
