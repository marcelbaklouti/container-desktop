export const site = {
  name: "Container Desktop",
  tagline: "The Mac app for Apple's container runtime",
  description:
    "Container Desktop is a free, open source Mac app for Apple's container runtime. Launch Compose files as stacks, browse and edit the files inside containers, manage images, volumes, and networks, and move over from Docker with your data.",
  url: "https://container-desktop.vercel.app",
  repo: "https://github.com/marcelbaklouti/container-desktop",
  releases: "https://github.com/marcelbaklouti/container-desktop/releases/latest",
  composeFile: "https://github.com/marcelbaklouti/container-desktop/blob/main/examples/meridian/compose.yaml",
  issues: "https://github.com/marcelbaklouti/container-desktop/issues/new",
  license: "https://github.com/marcelbaklouti/container-desktop/blob/main/LICENSE",
  changelog: "https://github.com/marcelbaklouti/container-desktop/blob/main/CHANGELOG.md",
  version: "1.8.1",
  size: "10.5 MB",
};

export const nav = [
  { label: "Compose", href: "#compose" },
  { label: "Files", href: "#files" },
  { label: "Migration", href: "#migration" },
  { label: "Screens", href: "#screens" },
  { label: "Compare", href: "#compare" },
  { label: "Questions", href: "#questions" },
];

export const hero = {
  title: "The Mac app for Apple’s container runtime",
  lead: "Run Linux containers from a native window. Launch a Compose file as one stack, open the files inside any container, and bring your containers over from Docker with their data.",
  facts: `Free and open source. Version ${site.version}, ${site.size}. Needs Apple Silicon and macOS 26.`,
};

export const compose = {
  title: "Launch a Compose file as one stack",
  body: "Volumes and networks come first, then the services in dependency order. In this file, Meilisearch waits until Postgres is healthy. Services reach each other by name, as they do in Docker.",
  keys: "It also reads profiles, include, extends, override files, .env and env_file, restart, build, entrypoint, user, and working_dir.",
};

export const kernels = {
  title: "Every container gets its own Linux kernel",
  shared: {
    name: "Docker Desktop",
    body: "All containers run inside one Linux virtual machine and share its kernel.",
  },
  own: {
    name: "Apple’s container runtime",
    body: "Each container starts in a small virtual machine of its own, with its own kernel and its own IP address.",
  },
  note: "Container Desktop drives Apple’s container command. What you start in the app shows up in the terminal, and the other way round.",
};

export const files = {
  title: "Open a container and edit its files",
  body: "The Files tab shows every folder of a running container, and columns sort as in the Finder. Open a config file, change a line, and save it with ⌘S.",
  more: "Drag files in and out, look at them with the space bar, and search by name. Volumes open the same way.",
};

export const restart = {
  title: "Crashed containers start again",
  body: "Apple’s runtime leaves a container stopped once its process ends. Container Desktop starts it again, by the restart policy you choose.",
  steps: [
    { title: "It ends", body: "The app reads why. Code 139 means it crashed, code 137 often means it ran out of memory." },
    { title: "It restarts", body: "After 100 milliseconds, then after twice as long each time, up to a minute." },
    { title: "It runs again", body: "If it has a health check, the app keeps checking that it answers." },
  ],
  note: "This works while the app is open. The menu bar is enough, no window is needed.",
};

export const migration = {
  title: "Move from Docker with your data",
  steps: [
    { title: "The image is copied", body: "Straight from Docker, so images you built yourself come along." },
    { title: "The original stops", body: "From here on nothing writes to its volumes." },
    { title: "The volume data is copied", body: "A volume that already exists on Apple’s runtime is never overwritten." },
    { title: "The copy starts", body: "With the same ports, environment, mounts, and labels." },
  ],
  note: "If a step fails, the original starts in Docker again. Nothing in Docker is deleted.",
};

/** Something in a screenshot that can be clicked, in its pixels. */
export type Hotspot = { to: string; x: number; y: number; width: number; height: number };

export type Screen = {
  id: string;
  name: string;
  keys?: string;
  body: string;
  /** The picture of the main window. */
  window: string;
  /** What lies above the window: a window of its own, or the menu bar. */
  above?: { src: string; width: number; height: number; at: "center" | "menubar" };
  hotspots: Hotspot[];
};

export const windowSize = { width: 2312, height: 1304 };

const sidebar: Hotspot[] = [
  ["containers", 168],
  ["stacks", 217],
  ["images", 269],
  ["networks", 320],
  ["volumes", 368],
  ["machines", 416],
  ["system", 683],
].map(([to, middle]) => ({ to: String(to), x: 20, y: Number(middle) - 25, width: 376, height: 50 }));

const inspectorTabs: Hotspot[] = [
  { to: "containers", x: 1622, y: 360, width: 126, height: 46 },
  { to: "stats", x: 1882, y: 360, width: 128, height: 46 },
  { to: "files", x: 2014, y: 360, width: 130, height: 46 },
];

export const screens: Screen[] = [
  { id: "containers", name: "Containers", keys: "⌘1", body: "Processor and memory for each container and each stack, with ports, connection strings, and health checks beside the list.", window: "/screens/Container.png", hotspots: [...sidebar, ...inspectorTabs] },
  { id: "stats", name: "Stats", body: "Processor, memory, network, and disk as charts, while the container runs.", window: "/screens/Stats.png", hotspots: [...sidebar, ...inspectorTabs] },
  { id: "files", name: "Files", body: "A container can open in its own window. Here is its Files tab, with an orange dot on everything that changed since the image was built.", window: "/screens/Container.png", above: { src: "/screens/Files.png", width: 1640, height: 1280, at: "center" }, hotspots: [] },
  { id: "stacks", name: "Stacks", keys: "⌘2", body: "Stop, restart, or relaunch a Compose project as a whole, or one of its services.", window: "/screens/Stacks.png", hotspots: sidebar },
  { id: "images", name: "Images", keys: "⌘3", body: "Build from a Dockerfile, tag, push, export, and see which images a container still uses.", window: "/screens/Images.png", hotspots: [...sidebar, { to: "hub", x: 1282, y: 16, width: 72, height: 72 }] },
  { id: "hub", name: "Docker Hub", body: "Search, choose a version, and run it. Known images come with their ports and data folders filled in.", window: "/screens/Download.png", hotspots: [{ to: "images", x: 1752, y: 150, width: 130, height: 66 }] },
  { id: "networks", name: "Networks", keys: "⌘4", body: "Every network with its members and address range.", window: "/screens/Networks.png", hotspots: sidebar },
  { id: "volumes", name: "Volumes", keys: "⌘5", body: "The real size on disk and who uses it. Browse, copy, back up, and restore.", window: "/screens/Volumes.png", hotspots: sidebar },
  { id: "machines", name: "Machines", keys: "⌘6", body: "Linux systems that keep their state, with the processors and memory you give them and a shell.", window: "/screens/Machines.png", hotspots: sidebar },
  { id: "system", name: "System", body: "Installs and updates Apple’s runtime, shows where the disk space went, and lists what can be freed.", window: "/screens/System.png", hotspots: sidebar },
  { id: "goto", name: "Go To", keys: "⌘K", body: "Type a few letters to open any container, stack, image, or volume.", window: "/screens/GoTo.png", hotspots: [{ to: "containers", x: 1610, y: 256, width: 130, height: 66 }] },
  { id: "menubar", name: "Menu bar", body: "Stop or restart a container or a whole stack while the window is closed.", window: "/screens/Container.png", above: { src: "/screens/Menubar.png", width: 680, height: 844, at: "menubar" }, hotspots: [] },
];

export const logs = {
  title: "One log for the whole stack",
  body: "All services write into one view, each in its own color. This is a real start of the stack above. Click a container to leave it out, or search.",
};

export const compare = {
  title: "How it compares with Docker Desktop",
  columns: ["Container Desktop", "Docker Desktop", "container command"],
  groups: [
    {
      name: "What you gain",
      rows: [
        ["Linux kernel", "One per container", "One shared by all", "One per container"],
        ["Interface", "Native SwiftUI app", "Electron app", "Terminal"],
        ["Containers from Docker", "Moved with their volumes", "Already there", "Set up again by hand"],
        ["Price at work", "Free", "Paid above 250 employees or $10 million in revenue", "Free"],
      ],
    },
    {
      name: "What stays",
      rows: [
        ["Compose files", "Yes", "Yes", "No"],
        ["Files inside a container", "Browse and edit", "Browse and edit", "Copy in and out"],
        ["Restarts and health checks", "While the app is open", "While Docker Desktop is running", "No"],
      ],
    },
    {
      name: "What you give up",
      rows: [
        ["Engine", "Apple’s container runtime", "Docker Engine", "Apple’s container runtime"],
        ["Docker API", "No", "Yes", "No"],
      ],
    },
  ],
  note: "Some tools talk to the Docker Engine directly, such as Testcontainers. They still need Docker, and both apps can stay installed on the same Mac.",
};

export type FAQItem = { question: string; answer: string };

export const faq = {
  title: "Questions about Container Desktop",
  ask: "Is yours missing?",
  items: [
    {
      question: "Is Container Desktop free for companies?",
      answer:
        "Yes, at any size. It is open source under the Apache 2.0 license. There is no account, no subscription, and no tracking.",
    },
    {
      question: "Can I run my docker-compose.yml on Apple's container runtime?",
      answer:
        "Yes. Open the file with Launch Stack. Container Desktop creates the volumes and networks, builds services that have a build section, and starts everything in dependency order.",
    },
    {
      question: "How is this different from Docker Desktop or OrbStack?",
      answer:
        "Docker Desktop and OrbStack run the Docker Engine. Container Desktop is an app for the container runtime that Apple publishes for macOS.",
    },
    {
      question: "What can it not do yet?",
      answer:
        "Apple's runtime has no service that restarts containers or checks their health, so the app does both, and only while it is open. The menu bar is enough, no window is needed. There is no Docker API.",
    },
    {
      question: "What do I need to run it?",
      answer:
        "A Mac with Apple Silicon and macOS 26 Tahoe or later. If Apple's container command is missing, the app downloads the official release, checks its signature, and installs it after you enter an administrator password.",
    },
    {
      question: "What happens to my containers in Docker when I migrate?",
      answer:
        "They stay in Docker, stopped. If anything goes wrong during the move, they start there again, so you can go back at any time.",
    },
    {
      question: "Is Container Desktop made by Apple?",
      answer:
        "No. It is an independent open source project and is not affiliated with, endorsed by, or sponsored by Apple.",
    },
    {
      question: "How do I know the download is safe?",
      answer:
        "It is signed with a registered Apple Developer ID and notarized by Apple. The release notes list its SHA-256 checksum, updates must carry the same signature, and the source code is public.",
    },
  ] as FAQItem[],
};

export const download = {
  title: `Download Container Desktop ${site.version}`,
  facts: [
    ["File", `Container-Desktop-${site.version}.dmg, ${site.size}`],
    ["Mac", "Apple Silicon with macOS 26 Tahoe or later"],
    ["Runtime", "container 1.0.0 or later. The app installs Apple’s signed release if it is missing"],
    ["Signature", "Developer ID, notarized by Apple"],
    ["License", "Apache 2.0, free at work"],
  ],
};

export const legal =
  "Container Desktop is an independent open source project and is not affiliated with, endorsed by, or sponsored by Apple Inc. Apple, macOS, and Apple Silicon are trademarks of Apple Inc. Docker and other product names and logos are trademarks of their owners.";
