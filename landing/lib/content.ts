import type { IconName } from "@/components/Icon";

export const site = {
  name: "Container Desktop",
  tagline: "The native Mac app for Apple's container runtime",
  description:
    "Container Desktop is a free, open source Mac app for Apple's container runtime. Run whole Compose stacks with combined live logs, browse and edit the files inside containers, manage images, volumes, and networks, and move over from Docker with your data.",
  url: "https://container-desktop.vercel.app",
  repo: "https://github.com/marcelbaklouti/container-desktop",
  releases: "https://github.com/marcelbaklouti/container-desktop/releases/latest",
  version: "1.8.0",
  requirements: "Apple Silicon · macOS 26 Tahoe or later",
};

export const nav = {
  links: [
    { label: "Features", href: "#features" },
    { label: "How it works", href: "#how-it-works" },
    { label: "Compare", href: "#compare" },
    { label: "FAQ", href: "#faq" },
  ],
};

export type Screenshot = {
  src?: string;
  label: string;
  width: number;
  height: number;
};

export const hero = {
  badge: "Free & open source · Built for macOS 26 on Apple Silicon",
  title: "Your containers, finally at home on the Mac.",
  subtitle:
    "Apple built a fast, lightweight container runtime into macOS. Container Desktop gives it the app it deserves: launch whole Compose stacks, open the files inside any container, and bring your containers over from Docker. Your data comes with you.",
  terminal: {
    command: "container run -d --name web -p 8080:80 nginx:latest",
    punchline: "You could type that. Or you could just click Run.",
  },
  screenshot: {
    src: "/screens/Container.png",
    label: "Containers",
    width: 2312,
    height: 1304,
  } as Screenshot,
};

export const proofPoints = [
  "100% Swift and SwiftUI, zero Electron",
  "No accounts, no tracking, no license fees",
  "Signed and notarized for Gatekeeper",
  "Apache 2.0, built in the open",
];

export type Highlight = { icon: IconName; title: string; body: string };

export const highlights: Highlight[] = [
  {
    icon: "arrow-right",
    title: "Leave Docker in an afternoon",
    body: "Pick your containers and they move over with their images, settings, and the data in their volumes. Nothing is ever deleted from Docker.",
  },
  {
    icon: "stack",
    title: "Stacks that feel like one thing",
    body: "Your compose project is one unit here. Start it, stop it, relaunch it, and watch every service's logs stream together in color.",
  },
  {
    icon: "bolt",
    title: "Native, and it shows",
    body: "Real SwiftUI, Liquid Glass, and the keyboard shortcuts you expect. Dates, times, and sizes follow your Mac's own settings, down to the last detail.",
  },
  {
    icon: "activity",
    title: "Always one glance away",
    body: "Live CPU and memory on every container, totals per project, and a menu bar that can stop a whole stack while your main window stays closed.",
  },
];

export type FeatureSection = {
  id: string;
  eyebrow: string;
  icon: IconName;
  title: string;
  body: string;
  bullets: string[];
  screenshot: Screenshot;
};

export const features: FeatureSection[] = [
  {
    id: "stacks",
    eyebrow: "Stacks",
    icon: "stack",
    title: "Run your whole app as one unit.",
    body: "You do not think in five containers. You think in one app. Every Compose project appears as a single thing with live status, resource use, and controls for the whole stack or any single service. The combined log view streams every service together, each line colored by where it came from, searchable, filterable, and ready to pop out into its own window.",
    bullets: [
      "Reads profiles, includes, overrides, health checks, and .env files",
      "Services find each other by name, as they do in Docker",
      "Relaunch any time from the remembered compose file",
    ],
    screenshot: { src: "/screens/Stacks.png", label: "Stacks", width: 2312, height: 1304 },
  },
  {
    id: "migrate",
    eyebrow: "Migration",
    icon: "arrow-right",
    title: "Switch from Docker without losing a thing.",
    body: "The scary part of switching runtimes is your data. Pick the containers you want, and Container Desktop brings over the images, the configuration, and the contents of your named volumes. Each original stops before its data is copied, so a database arrives in one piece. If anything goes wrong, the original runs in Docker again.",
    bullets: [
      "Volume data moves too, even from volumes without a container",
      "Compose groups and labels carry over",
      "Nothing is ever deleted from Docker",
    ],
    screenshot: { src: "/screens/Migration.png", label: "Migrate from Docker", width: 2312, height: 1304 },
  },
  {
    id: "files",
    eyebrow: "Files",
    icon: "folder",
    title: "A Finder for the inside of your containers.",
    body: "Open any running container and look around as you would on your Mac. Folders unfold in place, columns sort, and a dot marks everything that changed since the image was built. Edit a config file right there, press Space for Quick Look, or drag files in and out. Volumes open the same way.",
    bullets: [
      "Edit text files in place and save with Command S",
      "See at a glance what changed since the image",
      "Drag and drop between the container and your Mac",
    ],
    screenshot: { src: "/screens/Files.png", label: "Files", width: 1640, height: 1280 },
  },
  {
    id: "images",
    eyebrow: "Images",
    icon: "layers",
    title: "Docker Hub, the way an app store should feel.",
    body: "Find an image, read what it does, pick a version, and run it. Ports, data folders, and the settings an image needs are suggested for you, so a database starts on the first try. Have a docker run command from a README? Paste it and it becomes a filled in form.",
    bullets: [
      "Search Docker Hub and choose the version",
      "Build from a Dockerfile with live output",
      "See what is in use before you clean up",
    ],
    screenshot: { src: "/screens/Download.png", label: "Docker Hub", width: 2312, height: 1304 },
  },
  {
    id: "machines",
    eyebrow: "Machines",
    icon: "server",
    title: "A full Linux system, one click away.",
    body: "Sometimes you want a whole Linux to work in, one that is still there tomorrow. Machines are exactly that: persistent systems with the processors and memory you choose and your home folder at hand. They live next to your containers, which each run in a lightweight virtual machine of their own.",
    bullets: [
      "Create one with exactly the resources you want",
      "Change processors and memory later",
      "Open a shell right from the list",
    ],
    screenshot: { src: "/screens/Machines.png", label: "Machines", width: 2312, height: 1304 },
  },
  {
    id: "system",
    eyebrow: "System & updates",
    icon: "shield",
    title: "From zero to running in one sitting.",
    body: "No runtime installed yet? Container Desktop downloads Apple's official release, verifies the signature, and installs it for you. After that it keeps both itself and the runtime current, shows where your disk space went, and gives it back when you ask.",
    bullets: [
      "Guided, verified install of the container CLI",
      "Free up space, with a clear list of what goes",
      "Local DNS domains for container hostnames",
    ],
    screenshot: { src: "/screens/System.png", label: "System", width: 2312, height: 1304 },
  },
];

export const manifesto =
  "No accounts. No tracking. No license fees. Just your containers, running the way Apple intended.";

export type Step = {
  number: string;
  title: string;
  body: string;
};

export const howItWorks = {
  title: "Up and running in three steps",
  subtitle: "From an empty Mac to a running stack.",
  steps: [
    {
      number: "01",
      title: "Install in a minute",
      body: "Download the DMG, drag it to Applications, and open it. If Apple's container runtime is missing, the app installs the official signed release for you after one admin prompt.",
    },
    {
      number: "02",
      title: "Bring your containers",
      body: "Coming from Docker? Choose Migrate and pick what moves: images, settings, and volume data come along. Starting fresh? Launch a compose file, or pick an image from Docker Hub and click Run.",
    },
    {
      number: "03",
      title: "Manage it like a Mac app",
      body: "Stacks, live logs, stats, and a menu bar that keeps working with the window closed. Keyboard shortcuts everywhere, and errors that offer the fix instead of an apology.",
    },
  ] as Step[],
};

export type CompareRow = {
  label: string;
  cli: boolean | null;
  dockerDesktop: boolean | null;
  containerDesktop: boolean;
};

export const compare = {
  title: "Why not just use the terminal?",
  subtitle:
    "You still can, any time. Every action in Container Desktop maps to a container command, so the app and your terminal always agree. Here is what the app adds, honestly.",
  columns: ["The container CLI", "Docker Desktop", "Container Desktop"],
  rows: [
    { label: "Built for Apple's container runtime", cli: true, dockerDesktop: false, containerDesktop: true },
    { label: "Native Mac app, no Electron", cli: null, dockerDesktop: false, containerDesktop: true },
    { label: "Compose stacks on Apple's runtime", cli: false, dockerDesktop: false, containerDesktop: true },
    { label: "One click migration from Docker, data included", cli: false, dockerDesktop: false, containerDesktop: true },
    { label: "Visual logs, stats, and inspectors", cli: false, dockerDesktop: true, containerDesktop: true },
    { label: "Browse and edit files inside a container", cli: false, dockerDesktop: true, containerDesktop: true },
    { label: "Every container in its own lightweight virtual machine", cli: true, dockerDesktop: false, containerDesktop: true },
    { label: "Free for commercial use at any company size", cli: true, dockerDesktop: false, containerDesktop: true },
    { label: "Restarts and health checks while the app is closed", cli: false, dockerDesktop: true, containerDesktop: false },
    { label: "Docker API for tools that talk to the engine directly", cli: false, dockerDesktop: true, containerDesktop: false },
  ] as CompareRow[],
  footnote:
    "Docker Desktop is excellent software for the Docker engine, and the last two rows are good reasons to keep it around. Container Desktop exists for people who want Apple's runtime with the same comfort.",
};

export type BentoCard = {
  icon: IconName;
  title: string;
  body: string;
  screenshot: Screenshot;
};

export const bento: BentoCard[] = [
  {
    icon: "activity",
    title: "Live stats",
    body: "Processor, memory, network, and disk as they happen, for one container or a whole project.",
    screenshot: { src: "/screens/Stats.png", label: "Stats", width: 2312, height: 1304 },
  },
  {
    icon: "search",
    title: "Go To",
    body: "Press Command K, type a few letters, and land on any container, stack, image, or volume.",
    screenshot: { src: "/screens/GoTo.png", label: "Go To", width: 2312, height: 1304 },
  },
  {
    icon: "drive",
    title: "Volumes",
    body: "See the real size of every volume and who uses it. Browse its files, copy it, or back it up to your Mac.",
    screenshot: { src: "/screens/Volumes.png", label: "Volumes", width: 2312, height: 1304 },
  },
  {
    icon: "network",
    title: "Networks",
    body: "Give related containers their own network so they find each other by name, with or without internet access.",
    screenshot: { src: "/screens/Networks.png", label: "Networks", width: 2312, height: 1304 },
  },
];

export type Capability = { icon: IconName; title: string; body: string };

export const capabilities: Capability[] = [
  { icon: "arrow-right", title: "Migrate from Docker", body: "Move containers over with their images, settings, and volume data." },
  { icon: "box", title: "Containers", body: "Run, inspect, duplicate, save as an image; searchable logs, stats, shell, and files." },
  { icon: "stack", title: "Stacks", body: "Manage Compose projects as one unit with combined logs and per service controls." },
  { icon: "network", title: "Networks & volumes", body: "Isolate containers, store data that outlives them, and see what uses what." },
  { icon: "server", title: "Machines & Kubernetes", body: "Keep a full Linux system at hand, or create a local cluster with container 1.8 or later." },
  { icon: "hammer", title: "Build & share", body: "Build from a Dockerfile, sign in to registries once, and push private images." },
  { icon: "globe", title: "DNS & hostnames", body: "Create local DNS domains and reach containers at name.domain." },
  { icon: "menubar", title: "Menu bar & notifications", body: "Quick actions per stack and container; alerts when something exits." },
  { icon: "bolt", title: "Shortcuts & Spotlight", body: "Start, stop, and restart containers from your own shortcuts or from Spotlight." },
  { icon: "shield", title: "Updates", body: "The app updates itself in the background. One click to restart and apply." },
];

export type FAQItem = { question: string; answer: string };

export const faq = {
  title: "Questions, answered",
  subtitle: "The things people ask before they hit Download.",
  items: [
    {
      question: "What is Container Desktop?",
      answer:
        "Container Desktop is a free, open source Mac app that gives Apple's container runtime a full graphical interface. You get containers, images, volumes, networks, Linux machines, Compose stacks with combined live logs, a file browser, and a migration from Docker that includes your data, all in a native SwiftUI app.",
    },
    {
      question: "Is Container Desktop really free?",
      answer:
        "Yes. It is open source under the Apache 2.0 license, free for personal and commercial use at any company size, with no accounts, no subscriptions, and no feature gates. The code is public on GitHub.",
    },
    {
      question: "Can I run my docker-compose.yml on Apple's container runtime?",
      answer:
        "Yes. Open your compose file with Launch Stack and Container Desktop creates the volumes and network, builds services that declare build sections, and starts everything in dependency order. Variables, .env files, profiles, includes, override files, health checks, and restart policies are understood, and services reach each other by name. The whole stack then appears as one unit in the Stacks area.",
    },
    {
      question: "How does the Docker migration work?",
      answer:
        "Pick the containers you want to move and Container Desktop does the rest: images transfer directly, named volumes are recreated and their data is copied over, and each container is rebuilt with its ports, environment, mounts, and labels. Each original stops before its data is copied, so nothing changes halfway through, and it runs in Docker again if anything goes wrong. Nothing is ever deleted from Docker, so you can switch back at any point.",
    },
    {
      question: "How is this different from Docker Desktop or OrbStack?",
      answer:
        "Docker Desktop and OrbStack run the Docker engine. Container Desktop is built for Apple's own container runtime, the one Apple ships for macOS. If you want to use Apple's runtime with the comfort of a real app, this is the tool. It is also fully native SwiftUI rather than a web view, and free regardless of company size.",
    },
    {
      question: "What can it not do yet?",
      answer:
        "Apple's runtime has no background service that restarts containers or checks their health, so Container Desktop does both itself, and only while it is open. A window is not needed, the menu bar is enough. There is also no Docker API, so tools that talk to the Docker engine directly, such as Testcontainers, still need Docker.",
    },
    {
      question: "What do I need to run it?",
      answer:
        "A Mac with Apple Silicon running macOS 26 Tahoe or later. You do not need to install anything else first: if Apple's container CLI is missing, the app offers to install the official signed release for you.",
    },
    {
      question: "Is Container Desktop made by Apple?",
      answer:
        "No. Container Desktop is an independent open source project and is not affiliated with, endorsed by, or sponsored by Apple. It builds on the container runtime that Apple publishes as open source.",
    },
    {
      question: "Is it safe to install?",
      answer:
        "The app is signed with a registered Apple Developer ID and notarized by Apple, so Gatekeeper verifies every download. Updates are checked against the same signature before they install, the runtime installer only accepts packages signed by Apple, and the entire source code is public if you want to see for yourself.",
    },
  ] as FAQItem[],
};

export const download = {
  title: "Give your containers a better home.",
  subtitle:
    "One small download, no account, and your first stack can be running in minutes. If it is not for you, your containers never even notice.",
  note: "The DMG is hosted on GitHub Releases with its SHA-256 checksum in the notes.",
};

export const legal = {
  short: "Not affiliated with Apple Inc.",
  long: "Container Desktop is an independent, open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc. Apple, macOS, and Apple Silicon are trademarks of Apple Inc. Container Desktop is native in look and feel but does not use Apple's logo or trade dress.",
};
