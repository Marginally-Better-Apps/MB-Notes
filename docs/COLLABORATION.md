# Classroom collaboration options

The target is iOS plus a small browser companion. Android is out of scope. The browser needs text, a basic pen, a laser pointer, and presentation navigation. It should show existing papers, PDFs, and converted slide decks. The first prototype can require a live connection to the host. The host owns and saves the note; guests can view and edit while connected.

Public PeerJS signaling and other third-party infrastructure are acceptable. We should not run an application backend. GitHub Pages can serve the browser client, including a single HTML bundle if that is useful for distribution.

## Recommendation

Keep SwiftUI, PencilKit, the native import pipeline, and the existing note files. Build a shared collaboration protocol and a small TypeScript browser client. First test a WebKit bridge that runs the same PeerJS transport in the iOS app. WebKit supports WebRTC in WKWebView, but data-channel lifecycle, backgrounding, message throughput, and recovery must be measured on a device before choosing this as the production transport. A native WebRTC transport is an alternative if that bridge proves unreliable.

This shares the network protocol and transport code while letting each client render its own UI. It does not require a second implementation of the native app. React Native would make sense if we wanted to rewrite the product UI in React. It would still need native components for PencilKit and modules for the existing importer. That is a broad rewrite with little benefit for this smaller web target. See [React Native's native platform documentation](https://reactnative.dev/docs/native-platform).

## A host-owned prototype

Use a star network. Ten participants need nine host-to-guest connections; a full mesh would need 45 connections. The host opens a session on the current note and shows a QR code containing a GitHub Pages join URL, a PeerJS host ID, a session identifier, and an invitation token. A browser opens the URL, connects, receives the note snapshot, and then receives accepted changes.

PeerJS uses PeerServer for signaling. Data connections use WebRTC; difficult networks may require TURN relay infrastructure. A static website alone does not provide either service. Public signaling meets the user's hosting constraint. Test classroom Wi-Fi rather than assuming a direct connection will always succeed. See [PeerJS setup](https://peerjs.com/client/getting-started) and its [networking FAQ](https://peerjs.com/client/faq).

The host serializes edits, gives every accepted operation a revision, saves it, and broadcasts it. Guest requests carry unique operation IDs so reconnects and retries do not create duplicates. A guest applies its local pen preview immediately and reconciles it when the host acknowledges the stroke. Text edits target stable text-box IDs. Concurrent changes to the same text box need an explicit rule even in the prototype; a short host-granted editing lease is simpler than silently replacing someone else's text. Drawing and text must remain separate editable objects.

Disconnected guests stop editing and clearly show connection state. A reconnect asks the same note's host for a fresh snapshot and accepted operations. This prototype does not merge disconnected edits, transfer host ownership, or keep guests editing after the host closes the session. Accepted changes are saved on the host. The note retains a stable document ID, while each sharing session gets a fresh session ID.

Presence, viewports, laser positions, and presentation clicks are transient messages. They do not enter the note or undo history. Follow-presenter is a guest choice. A laser move must never create ink.

## Import and drawing compatibility

Imports continue on iOS. The app already converts supported documents into page sources. Guests can receive rasterized page backgrounds for the prototype, with page IDs and dimensions plus editable overlays. This shows PDFs and supported converted slide decks without putting Office conversion in the browser. Browser-side imports and editing slide source objects are separate features.

PencilKit drawing archives are not a browser drawing format. The wire format needs stable stroke IDs, page or world coordinates, sample points, width, color, and any supported pressure information. Native rendering can keep PencilKit locally; the browser renders the shared samples. Completed strokes and object edits cross the reliable data channel. Live previews and lasers can be throttled independently. Images and background pages need chunked transfer, bounded buffers, cancellation, and on-demand loading so a large deck does not flood all nine guests at once.

## Offline merging later

Offline editing needs durable replicas and conflict-aware operations. A transport library alone cannot supply that. Automerge has interoperable Swift and JavaScript implementations, and its repository layer supplies storage and network adapters. This is a credible option without a React Native rewrite, but the exact document schema, undo semantics, and drawing size need a prototype. See [Automerge Swift](https://github.com/automerge/automerge-swift) and [Automerge repositories](https://automerge.org/docs/reference/repositories/).

Use CRDT text for concurrent character edits, stable object IDs for strokes and boxes, defined rules for geometry conflicts, and immutable attachments referenced by content hash. Test deletion against edits, page reordering, duplicated messages, disconnected concurrent work, restart, and reconnect until every replica has the same document. A promise of flawless merging would be premature; conflict behavior must be defined and demonstrated.

## Evidence before a rewrite

First prove two real clients, one iOS host and one browser, can join by QR, render a converted deck, edit text, draw, and reconnect. Then test ten participants with bounded bandwidth and memory, laser separation from saved ink, host closure, and a long document. Add protocol tests with dropped, duplicated, delayed, and reordered messages. Use one physical-device collaboration gate plus browser tests; the existing 8 GB Mac should run simulators and Maestro sequentially.

The first experiment should decide whether the shared PeerJS/WebKit bridge is reliable enough. It should not begin with a mechanical React Native migration.
