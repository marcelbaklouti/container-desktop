import SwiftUI

struct HelpTopic: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let systemImage: String
    let sections: [Section]

    struct Section {
        let heading: LocalizedStringKey
        let body: LocalizedStringKey
    }
}

struct HelpView: View {
    @State private var selection: HelpTopic.ID? = HelpTopic.all.first?.id

    var body: some View {
        NavigationSplitView {
            List(HelpTopic.all, selection: $selection) { topic in
                Label(topic.title, systemImage: topic.systemImage).tag(topic.id)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
            .navigationTitle("Help")
        } detail: {
            if let topic = HelpTopic.all.first(where: { $0.id == selection }) {
                HelpTopicView(topic: topic)
            } else {
                ContentUnavailableView("Select a Topic", systemImage: "questionmark.circle")
            }
        }
        .frame(minWidth: 760, minHeight: 540)
    }
}

private struct HelpTopicView: View {
    let topic: HelpTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Label(topic.title, systemImage: topic.systemImage)
                    .font(.largeTitle.bold())
                    .labelStyle(.titleAndIcon)

                ForEach(Array(topic.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(section.heading)
                            .font(.title3.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text(section.body)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: 660, alignment: .leading)
            .padding(36)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(topic.title)
    }
}

extension HelpTopic {
    static let all: [HelpTopic] = [
        HelpTopic(
            id: "start",
            title: "Getting Started",
            systemImage: "hand.wave",
            sections: [
                .init(heading: "What Container Desktop is",
                      body: "Container Desktop is a native Mac app for Apple’s container runtime. It drives the container command-line tool, so everything you do here matches what the tool does in Terminal."),
                .init(heading: "Installing the runtime",
                      body: "If the container tool isn’t installed, the start screen downloads Apple’s official, signed release and installs it after one administrator prompt. You can also install it yourself from github.com/apple/container."),
                .init(heading: "Starting the system",
                      body: "Containers run under a background service that keeps them alive when this app is closed. Container Desktop starts it when the app opens; turn that off in Settings → General. The foot of the sidebar always shows whether the system is running, with its CPU and memory. Click it to open System."),
            ]
        ),
        HelpTopic(
            id: "containers",
            title: "Containers",
            systemImage: "shippingbox",
            sections: [
                .init(heading: "Running a container",
                      body: "Click + and choose Run Container, or press ⌘N. Enter an image name, or paste a whole docker run command and the sheet fills itself in. For well-known images such as postgres, Fill In adds the port, a volume, and a password. If a port is taken, the sheet offers a free one."),
                .init(heading: "Starting and stopping",
                      body: "Each row has a Start or Stop button. Right-click for everything else, and select several containers to act on them together. Quitting Container Desktop doesn’t stop your containers."),
                .init(heading: "Logs, stats, files, and a shell",
                      body: "Select a container and switch tabs in the inspector: live logs with search, CPU and memory charts, its files, or a terminal. A stopped container shows the logs of its last run."),
                .init(heading: "Files",
                      body: "The Files tab lists what’s inside a container. Drag files in from Finder, save them to your Mac, or open a text file, edit it, and press ⌘S to write it back."),
                .init(heading: "Restart policies and health checks",
                      body: "Choose both in the Run sheet, or set them in a Compose file. Apple’s runtime has neither, so Container Desktop does the work: it restarts and checks containers while the app is open, including when only the menu bar item is showing."),
                .init(heading: "Duplicate, copy, and save",
                      body: "Duplicate opens the Run sheet with a container’s settings filled in. Copy Run Command puts the full command on the clipboard. Save as Image keeps the current state of a container as a new image."),
            ]
        ),
        HelpTopic(
            id: "stacks",
            title: "Stacks",
            systemImage: "rectangle.3.group",
            sections: [
                .init(heading: "One app, one unit",
                      body: "A stack is a whole app: several containers described by one Compose file. Start, stop, or restart everything at once, or work with a single service."),
                .init(heading: "Launching a stack",
                      body: "Click + in Stacks, press ⇧⌘N, or drop a Compose file on the Stacks list. Container Desktop creates the volumes and networks, downloads or builds the images with progress for each service, and starts everything in dependency order. Cancel stops at once and leaves what’s already running alone."),
                .init(heading: "Combined logs",
                      body: "The Logs tab merges the output of every service, each in its own color. Click a chip to hide a service, or Option-click to show only that one. Press ⇧⌘L to open the logs in their own window."),
                .init(heading: "Relaunching and deleting",
                      body: "A stack remembers its Compose file, so Relaunch Stack reads the file again and replaces each service once its new image is ready. Deleting a stack keeps its volumes unless you choose Delete Stack and Volumes."),
            ]
        ),
        HelpTopic(
            id: "compose",
            title: "Compose Files",
            systemImage: "doc.text",
            sections: [
                .init(heading: "What’s supported",
                      body: "Images and builds, ports, volumes and bind mounts, networks and aliases, environment and env_file, variables with a .env file, profiles, extends, include, override files, depends_on with conditions, health checks, restart policies, file-based secrets and configs, and CPU and memory limits."),
                .init(heading: "What isn’t",
                      body: "Each container is its own small virtual machine. There is no Docker socket, no sharing the Mac’s network or another container’s, no GPUs or Mac devices, and one container per service. The launch sheet lists every setting it can’t apply before anything starts."),
                .init(heading: "Reaching other services",
                      body: "Services find each other by name, as they do in Docker. Use host.docker.internal to reach a server on your Mac."),
            ]
        ),
        HelpTopic(
            id: "migrate",
            title: "Migrate from Docker",
            systemImage: "shippingbox.and.arrow.backward",
            sections: [
                .init(heading: "Moving over",
                      body: "In Containers, click + and choose Migrate from Docker. Pick the containers you want: images, settings, restart policies, and the data in named volumes come along, and Compose projects stay grouped. Volumes that no container uses can come along too. Docker needs to be running so its data can be read."),
                .init(heading: "Your Docker containers are safe",
                      body: "An original is stopped just before its data is copied, so nothing is lost in between, and it’s never deleted. If the copy doesn’t start, the original runs again."),
                .init(heading: "What doesn’t carry over",
                      body: "Settings that Apple’s runtime has no equivalent for are left out, and each container lists what changed. Docker and Container Desktop can’t use the same port at the same time, so keep the originals stopped while you work here."),
            ]
        ),
        HelpTopic(
            id: "images",
            title: "Images",
            systemImage: "square.stack.3d.up",
            sections: [
                .init(heading: "Downloading",
                      body: "Click Download Image to browse popular images or search Docker Hub. Get downloads an image, and the same button then says Run. Open an image to see its size, when it was updated, and its other versions. Downloads continue when you close the sheet."),
                .init(heading: "Other registries",
                      body: "Type a full name such as ghcr.io/owner/app to download from any registry. Sign in under Registries first if the image is private."),
                .init(heading: "Building and sharing",
                      body: "Build an image from a Dockerfile, push it to a registry, or export it to a file. Building starts the builder when it’s needed."),
                .init(heading: "Freeing up space",
                      body: "Each row shows which container uses the image. Delete Unused Images, in the More menu, deletes the rest. System → Free Up Space shows what images, containers, and volumes would give back before you decide."),
            ]
        ),
        HelpTopic(
            id: "netvol",
            title: "Networks & Volumes",
            systemImage: "network",
            sections: [
                .init(heading: "Networks",
                      body: "Put related containers on their own network to keep them apart from the rest. Containers on the same network reach each other by name while Container Desktop is open. The built-in network can’t be removed."),
                .init(heading: "Volumes",
                      body: "Volumes keep data when a container is deleted. Select one to see what it holds in the Files tab and which containers use it."),
                .init(heading: "Backing up",
                      body: "Back Up saves a volume to a file, and Restore a Backup, in the More menu, turns that file into a volume again. Duplicate makes a copy to experiment with. Deleting a volume deletes its data, which can’t be undone."),
            ]
        ),
        HelpTopic(
            id: "machines",
            title: "Machines & Kubernetes",
            systemImage: "server.rack",
            sections: [
                .init(heading: "Machines",
                      body: "A machine is a complete Linux system that keeps its state, with your home folder available inside. Use one as a Linux workstation. Containers don’t run in machines; each has its own lightweight virtual machine."),
                .init(heading: "Kubernetes",
                      body: "Create a cluster to try your manifests on your Mac. Container Desktop adds it to kubectl, and can share the images on this Mac with it. A cluster can’t be stopped and started again, only deleted."),
            ]
        ),
        HelpTopic(
            id: "dns",
            title: "DNS & Registries",
            systemImage: "globe",
            sections: [
                .init(heading: "Local domains",
                      body: "Add a domain in System to reach containers at name.domain from your Mac. macOS asks for an administrator, because this changes how your Mac looks up names. Then choose the domain in the Run sheet."),
                .init(heading: "Registries",
                      body: "Sign in under Registries to download and push private images. The container tool stores your password in the keychain."),
            ]
        ),
        HelpTopic(
            id: "menubar",
            title: "Menu Bar & Notifications",
            systemImage: "menubar.rectangle",
            sections: [
                .init(heading: "Menu bar",
                      body: "The menu bar item shows what’s running, with Stop, Restart, and Open for each container and one button to stop a whole stack. It stays when you close the main window."),
                .init(heading: "Notifications",
                      body: "Container Desktop can tell you when a container exits unexpectedly or the system stops. Choose which in Settings → Notifications."),
                .init(heading: "Shortcuts app",
                      body: "Build shortcuts that start, stop, restart, or list containers, or that start and stop the container system."),
            ]
        ),
        HelpTopic(
            id: "updates",
            title: "Updates",
            systemImage: "arrow.down.circle",
            sections: [
                .init(heading: "Container Desktop",
                      body: "The app checks for updates daily, downloads them in the background, and verifies the developer’s signature. It never restarts on its own: choose Restart to Update when it suits you."),
                .init(heading: "The container runtime",
                      body: "System shows when Apple releases a new version. Updating stops the system, installs Apple’s signed package after an administrator prompt, and starts the system again."),
            ]
        ),
        HelpTopic(
            id: "shortcuts",
            title: "Keyboard Shortcuts",
            systemImage: "command",
            sections: [
                .init(heading: "Everywhere",
                      body: "⌘K goes to any container, stack, image, volume, or network by name. ⌘1 to ⌘9 and ⌘0 switch areas. ⌘N creates in the current area, ⇧⌘N launches a stack, ⌘R refreshes, ⌘F searches, ⌥⌘I shows or hides the inspector, and ⌘⌫ deletes the selection after asking. The Actions menu has everything the selection can do."),
                .init(heading: "Logs",
                      body: "⌘F searches, ⌘G and ⇧⌘G step through the matches, and ⇧⌘L opens a stack’s logs in their own window."),
                .init(heading: "Selecting several",
                      body: "⌘-click adds an item and ⇧-click extends the range. Right-click to act on all of them; the menu shows only what fits the selection."),
            ]
        ),
    ]
}
