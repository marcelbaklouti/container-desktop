# Container Desktop — landing page

Marketing site for **Container Desktop**, the native macOS app for Apple's `container` runtime.

Built with **Next.js 16** (App Router), **React 19**, **Tailwind CSS v4**, **three.js**, and **pnpm**.

<p align="center">
  <img src="public/screens/Container.png" width="820" alt="Container Desktop" />
</p>

## Develop

```sh
pnpm install
pnpm dev          # http://localhost:3000
pnpm build        # production build (Turbopack)
pnpm lint         # ESLint (flat config)
```

## Editing content

All copy lives in **`lib/content.ts`**. The example stack on the page (names, ports, addresses, memory) is in **`lib/stack.ts`**, its log in **`lib/logs.ts`**. Both come from a real run of `examples/meridian`.

## The 3D scene

`components/yard/` draws the first six chapters in one WebGL canvas. The page and the scene share `lib/yard.ts`; **`lib/story.ts`** decides what happens at which scroll position, for both.

- `geometry.ts` builds the containers, `livery.ts` paints their names, `materials.ts` holds the shaders, `interior.ts` is what stands inside an opened one, `poses.ts` says where everything stands, and `world.ts` draws it. It draws only while something moves; a phone sways gently.
- Nothing may pass through anything else. **`npx tsx scripts/check-yard.ts`** steps through the whole scroll and measures it; run it after every change to `poses.ts`.
- Each chapter leaves a `data-room` free, and the scene fits itself into it. Light and dark follow the system.
- three.js loads after the page, and only where WebGL works.
- With Reduce Motion on, or without WebGL, each chapter shows a still from `public/yard/`. After a change to the scene, take those stills again, light and dark (1500 × 1200, transparent).
- `Doors.tsx` is a small shader of its own: the two doors in front of the download.
- Everything between follows the scroll through `lib/useEnter.ts`.

## Screenshots

The app screenshots live in **`public/screens/`** and are listed in `lib/content.ts`. `Migration.png` is used by the main README only. The clickable places in the app window are pixels of these pictures, in the same file. To refresh one, replace the PNG and update its size in `content.ts` if it changed.

## App icon

`public/logo.png`, `app/icon.png`, and `app/apple-icon.png` are exports of `Containers/AppIcon.icon`, which opens in Icon Composer.

## Deploy (Vercel)

- Import the repo on Vercel and set **Root Directory = `landing`**.
- Before going live, set the real domain in **`lib/content.ts` → `site.url`** (used for `metadataBase` and the share image).

## Legal

Container Desktop is an independent, open-source project and is **not affiliated with, endorsed by, or sponsored by Apple Inc.** Apple, macOS, and Apple Silicon are trademarks of Apple Inc.
