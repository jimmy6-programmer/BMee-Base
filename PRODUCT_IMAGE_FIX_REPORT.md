BMee — Fix Product Image Bucket and Multi-Image Persistence


### Step 1 — Inspection

Admin ProductsPage uploads to service-images; stores all in image_urls with image_url as first. Mobile parses image_urls, gallery renders all. No product-images refs in repo; bucket config unverifiable.

### Step 2 — Storage bucket

Cannot verify product-images exists/config from repo. Requires Supabase Dashboard check (bucket existence, public/read policies, CORS). Do not claim configured.

### Step 3 — Multi-image persistence

Already correct in admin (collect all uploads in order, sync image_url to first). Mobile parses image_urls correctly.

### Step 4 — Mobile gallery

Gallery renders all URLs via PageView; improved filtering. Detail provider passes all image_urls.

### Step 5 — Validation

Flutter product_currency_test.dart: 8/8 passed. Admin ProductsPage.tsx: no TS errors. Changed: apps/mobile/lib/features/products/screens/product_detail_screen.dart (defensive filtering). No scope creep.
