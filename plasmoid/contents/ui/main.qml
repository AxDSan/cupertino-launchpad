import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Effects
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.private.kicker as Kicker
import org.kde.kirigami as Kirigami
import org.kde.plasma.extras as PlasmaExtras

PlasmoidItem {
    id: root

    // Light is the kit; dark is derived from the Cupertino token spec.
    readonly property bool dark: Kirigami.Theme.backgroundColor.hsvValue < 0.5
    readonly property color textColor: dark ? "#ECEDEF" : "#1F2328"
    readonly property color secondaryColor: dark ? "#A1A6AF" : "#6B7280"
    readonly property color tertiaryColor: dark ? "#6B7280" : "#A1A6AF"
    readonly property color fieldColor: dark ? "#2F3237" : "#E9EAEE"
    readonly property color overlayColor: dark ? "#1C1D20" : "#F6F7F8"
    readonly property real overlayOpacity: dark ? 0.8 : 0.74

    readonly property int cols: 7
    readonly property int rows: 5
    readonly property int perPage: cols * rows
    readonly property int cellW: 132
    readonly property int cellH: 112
    readonly property int iconSize: 72

    // ---- Folders (iOS-style) -------------------------------------------------
    // Persisted in the applet config as JSON: [{ id, name, apps: [ <desktop url>, ... ] }]
    property var folderList: []
    property string openFolderId: ""
    property bool renameFocus: false

    // Drag-to-group state (a floating icon follows the pointer).
    property bool dragging: false
    property bool cellDragging: false      // an app drag is in progress
    property bool editMode: false          // jiggle mode: drag apps onto each other
    property bool uiTapHandled: false      // another handler claimed this tap
    property string dragUrl: ""
    property string dragDecoration: ""
    property real dragX: 0
    property real dragY: 0
    // Home-screen arrangement, persisted: keys "a:<desktop url>" / "f:<folder id>".
    property var orderList: []
    property string dragKey: ""            // home-screen key of the dragged entry
    property string dragFolderId: ""       // folder tile being dragged (folders only reorder)
    property int previewIndex: -1          // live position of the dragged entry (others shift)
    property int folderDragIndex: -1       // ...and the same inside an open folder
    property int mergeCandidate: -1        // cell whose icon is under the pointer: drop merges
    property int mergeSlot: -1             // ...highlighted after a short dwell
    property int pendingIndex: -1          // reorder target waiting for the pointer to rest
    property string unfoldUrl: ""          // app dragged out of a folder: joins the grid as a gap
    property bool animateLayout: false     // cells glide to new slots during/after a drag
    property var armedItem: null           // long-pressed grid icon/folder: this press drags it
    Timer {
        id: mergeTimer
        interval: 380
        onTriggered: root.mergeSlot = root.mergeCandidate
    }
    // Icons make room only once the pointer rests in a gap, so sweeping across the grid
    // (e.g. towards an icon to drop onto) does not shuffle it.
    Timer {
        id: reorderTimer
        interval: 200
        onTriggered: root.applyPreview(root.pendingIndex)
    }
    Timer {
        id: layoutAnimOff
        interval: 450
        onTriggered: root.animateLayout = false
    }
    property string dragFromFolder: ""     // folder id while dragging out of an open folder
    property bool folderDragOut: false     // that drag has left the folder panel
    // Grid handlers are switched off while a folder is open. Disabling the grid *item*
    // instead made every Kirigami.Icon re-render in its disabled state (~0.5-1 s).
    readonly property bool gridInteractive: openFolderId === ""

    // Folder open/close progress: 0 closed, 1 open; OutBack overshoot is the "bubble".
    property real folderProgress: 0
    property point folderOrigin: Qt.point(0, 0)
    NumberAnimation {
        id: folderOpenAnim
        target: root
        property: "folderProgress"
        to: 1
        duration: 380
        easing.type: Easing.OutBack
        easing.overshoot: 1.6
    }
    NumberAnimation {
        id: folderCloseAnim
        target: root
        property: "folderProgress"
        to: 0
        duration: 240
        easing.type: Easing.InBack
        easing.overshoot: 1.4
        onFinished: root.openFolderId = ""
    }
    NumberAnimation {
        id: folderDragOutAnim
        target: root
        property: "folderProgress"
        to: 0
        duration: 200
        easing.type: Easing.OutCubic
    }
    onOpenFolderIdChanged: {
        if (openFolderId === "") {
            folderOpenAnim.stop();
            folderCloseAnim.stop();
            folderDragOutAnim.stop();
            folderProgress = 0;
            folderDragOut = false;
        }
    }

    Component.onCompleted: loadFolders()

    function loadFolders() {
        let list = [];
        try {
            const raw = String(Plasmoid.configuration.folders || "");
            if (raw.length)
                list = JSON.parse(raw);
        } catch (e) {
            list = [];
        }
        folderList = Array.isArray(list)
                ? list.filter(f => f && typeof f.id === "string" && Array.isArray(f.apps))
                : [];
        let order = [];
        try {
            const raw = String(Plasmoid.configuration.order || "");
            if (raw.length)
                order = JSON.parse(raw);
        } catch (e) {
            order = [];
        }
        orderList = Array.isArray(order) ? order.filter(k => typeof k === "string") : [];
    }

    function saveOrder(list) {
        orderList = list;
        Plasmoid.configuration.order = JSON.stringify(list);
        Qt.callLater(content.relayout);
    }

    // Assign a new array so every binding/repeater sees the change, then persist.
    function commitFolders(list) {
        if (openFolderId !== "" && !list.some(f => f.id === openFolderId))
            openFolderId = "";
        folderList = list;
        Plasmoid.configuration.folders = JSON.stringify(list);
        Qt.callLater(content.relayout);
    }

    function folderById(id) {
        for (let i = 0; i < folderList.length; ++i)
            if (folderList[i].id === id)
                return folderList[i];
        return null;
    }

    function folderOf(url) {
        for (let i = 0; i < folderList.length; ++i)
            if (folderList[i].apps.indexOf(url) !== -1)
                return folderList[i];
        return null;
    }

    function newFolderId() {
        return "f" + Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36);
    }

    function appItem(url) {
        for (let i = 0; i < apps.count; ++i) {
            const d = apps.itemAt(i);
            if (d && d.url === url)
                return d;
        }
        return null;
    }

    function folderItems(folder) {
        const out = [];
        if (!folder)
            return out;
        for (let i = 0; i < folder.apps.length; ++i) {
            const d = appItem(folder.apps[i]);
            if (d)
                out.push(d);
        }
        return out;
    }

    // Reverse-DNS vendor of a desktop id ("ai.storyteller.anicraft" -> "storyteller");
    // "" for ids such as "installer-ABDownloadManager_1.9.1_linux_x64".
    function vendorOf(url) {
        const p = String(url).split("/").pop().replace(/\.desktop$/, "").split(".");
        return (p.length >= 3 && /^[a-z]{2,4}$/i.test(p[0]) && /^[a-z][a-z0-9-]*$/i.test(p[1])) ? p[1] : "";
    }

    function prettyWord(w) {
        return w.length <= 3 ? w.toUpperCase() : w.charAt(0).toUpperCase() + w.slice(1);
    }

    // Folder name for apps grouped by hand: shared vendor, else shared first word of
    // the app names, else "New Folder".
    function folderNameFor(urls) {
        const vendors = urls.map(vendorOf);
        if (vendors[0] && vendors.every(v => v.toLowerCase() === vendors[0].toLowerCase()))
            return prettyWord(vendors[0]);
        const words = urls.map(u => {
            const d = appItem(u);
            return d ? String(d.name).trim().split(/\s+/)[0].replace(/[0-9]+$/, "") : "";
        });
        if (words[0] && words.every(w => w.toLowerCase() === words[0].toLowerCase()))
            return words[0];
        return i18n("New Folder");
    }

    function createFolderWith(url) {
        const f = { id: newFolderId(), name: folderNameFor([url]), apps: [url] };
        commitFolders(folderList.concat([f]));
        Qt.callLater(() => openFolder(f.id));
    }

    function moveToFolder(url, folderId) {
        const list = folderList.map(f => ({ id: f.id, name: f.name,
                                            apps: f.apps.filter(u => u !== url) }));
        for (let i = 0; i < list.length; ++i) {
            if (list[i].id === folderId) {
                list[i].apps.push(url);
                break;
            }
        }
        commitFolders(list.filter(f => f.apps.length > 0));
    }

    function removeFromFolder(url) {
        commitFolders(folderList.map(f => ({ id: f.id, name: f.name,
                                             apps: f.apps.filter(u => u !== url) }))
                                .filter(f => f.apps.length > 0));
    }

    function renameFolder(id, name) {
        const clean = String(name || "").trim();
        if (!clean)
            return;
        commitFolders(folderList.map(f => ({ id: f.id, name: f.id === id ? clean : f.name,
                                             apps: f.apps })));
    }

    function ungroup(id) {
        commitFolders(folderList.filter(f => f.id !== id));
    }

    function ungroupAll() {
        commitFolders([]);
    }

    // One-shot grouping by desktop-id vendor prefix (ai.storyteller.* -> "Storyteller").
    // Generic vendor buckets are left alone.
    // Groups ungrouped apps two ways and creates a folder per bucket with >= 3 apps:
    //  - desktop-id vendor prefix: ai.storyteller.* -> "Storyteller"
    //  - first word of the name, trailing digits dropped: "Qt6 Designer" -> "Qt"
    // Generic vendors (org.kde, org.gnome, ...) are left alone so KDE/GNOME apps
    // stay as-is, while tool families such as Qt, CGNS, LibreOffice get a folder.
    // Groups ungrouped apps two ways and creates a folder per bucket with >= 3 apps:
    //  - desktop-id vendor prefix: ai.storyteller.* -> "Storyteller"
    //  - first word of the name, trailing digits dropped: "Qt6 Designer" -> "Qt"
    // Generic vendors (org.kde, org.gnome, ...) are ignored as vendors, but their
    // apps still fall through to the name-prefix pass.
    function autoGroup() {
        const skipVendor = ["kde", "gnome", "github", "freedesktop", "kde4", "xfce", "mate", "qt"];
        const skipWord = ["the", "a", "an", "org", "com", "io", "net"];
        const inFolder = {};
        for (let i = 0; i < folderList.length; ++i)
            for (let j = 0; j < folderList[i].apps.length; ++j)
                inFolder[folderList[i].apps[j]] = true;

        const apps_ = [];
        const vendors = {};
        for (let i = 0; i < apps.count; ++i) {
            const d = apps.itemAt(i);
            if (!d || !d.url || inFolder[d.url])
                continue;
            apps_.push(d);
            const vendor = vendorOf(d.url);
            if (vendor && skipVendor.indexOf(vendor.toLowerCase()) === -1) {
                const key = vendor.toLowerCase();
                if (!vendors[key])
                    vendors[key] = { name: vendor, apps: [] };
                vendors[key].apps.push(d.url);
            }
        }

        // Only vendor buckets that are big enough are folders; the rest fall through
        // to name-prefix grouping (e.g. org.qt-project.qtcreator -> "Qt").
        const bigVendor = {};
        for (const key in vendors) {
            if (vendors[key].apps.length >= 3)
                for (let i = 0; i < vendors[key].apps.length; ++i)
                    bigVendor[vendors[key].apps[i]] = true;
        }

        const prefixes = {};
        for (let i = 0; i < apps_.length; ++i) {
            const d = apps_[i];
            if (bigVendor[d.url])
                continue;
            const word = String(d.name).trim().split(/\s+/)[0].replace(/[0-9]+$/, "");
            const lower = word.toLowerCase();
            if (word.length < 2 || skipWord.indexOf(lower) !== -1)
                continue;
            if (!prefixes[lower])
                prefixes[lower] = { name: word, apps: [] };
            prefixes[lower].apps.push(d.url);
        }

        let list = folderList.map(f => ({ id: f.id, name: f.name, apps: f.apps.slice() }));
        const add = (name, urls) => {
            const hit = list.find(f => f.name.toLowerCase() === name.toLowerCase());
            if (hit)
                hit.apps = hit.apps.concat(urls);
            else
                list.push({ id: newFolderId(), name: name, apps: urls });
        };
        for (const key in vendors) {
            const v = vendors[key];
            if (v.apps.length >= 3)
                add(prettyWord(v.name), v.apps);
        }
        for (const key in prefixes) {
            const p = prefixes[key];
            if (p.apps.length >= 3)
                add(p.name, p.apps);
        }
        commitFolders(list);
    }

    // A long press arms the pressed icon's DragHandler (plain drags keep paging). While
    // dragging, the other icons make room live; resting on an icon for a moment instead
    // targets it, and the drop then makes or fills a folder.
    function startDrag(item, url, decoration, fromFolderId, key) {
        dragging = true;
        cellDragging = true;
        dragUrl = url;
        dragDecoration = decoration;
        dragFromFolder = fromFolderId || "";
        dragKey = key;
        dragFolderId = key.indexOf("f:") === 0 ? key.slice(2) : "";
        folderDragOut = false;
        mergeTimer.stop();
        reorderTimer.stop();
        mergeCandidate = -1;
        mergeSlot = -1;
        previewIndex = -1;
        pendingIndex = -1;
        folderDragIndex = -1;
        layoutAnimOff.stop();
        animateLayout = true;
        const p = item.mapToItem(content, item.width / 2, item.height / 2);
        dragX = p.x;
        dragY = p.y;
    }

    function updateDrag(scenePoint) {
        if (!dragging)
            return;
        const p = content.mapFromItem(null, scenePoint.x, scenePoint.y);
        dragX = p.x;
        dragY = p.y;
        if (dragFromFolder !== "" && !folderDragOut) {
            const o = folderPanel.mapToItem(content, 0, 0);
            if (p.x >= o.x && p.y >= o.y && p.x <= o.x + folderPanel.width && p.y <= o.y + folderPanel.height) {
                // Inside the panel: preview the new position among the members.
                folderDragIndex = folderMemberIndexAt(p.x, p.y);
                return;
            }
            folderDragIndex = -1;
            // Left the panel: the folder collapses into its tile, the app joins the grid.
            folderDragOut = true;
            folderOpenAnim.stop();
            folderDragOutAnim.restart();
            unfoldUrl = dragUrl;
            content.relayout();
        }
        const slot = content.slotAt(p.x, p.y);
        const hit = content.cellAt(slot);
        if (hit && dragFolderId === "" && content.keyOf(hit) !== dragKey && content.inIconZone(p.x, p.y)) {
            reorderTimer.stop();
            if (mergeCandidate !== slot) {
                mergeCandidate = slot;
                mergeSlot = -1;
                mergeTimer.restart();
            }
            return;
        }
        mergeTimer.stop();
        mergeCandidate = -1;
        mergeSlot = -1;
        if (slot < 0 || searchField.text.trim() !== "") {
            reorderTimer.stop();
            return;
        }
        const index = Math.min(slot, content.visibleCount - 1);
        if (index === previewIndex) {
            reorderTimer.stop();
        } else if (index !== pendingIndex || !reorderTimer.running) {
            pendingIndex = index;
            reorderTimer.restart();
        }
    }

    function applyPreview(index) {
        if (index >= 0 && index !== previewIndex) {
            previewIndex = index;
            content.relayout();
        }
    }

    function finishDrag() {
        if (!dragging)
            return;
        const url = dragUrl;
        const key = dragKey;
        const fromFolder = dragFromFolder;
        const out = folderDragOut;
        const searching = searchField.text.trim() !== "";
        // A quick drop into a gap still lands there.
        if (reorderTimer.running) {
            reorderTimer.stop();
            if (!searching)
                applyPreview(pendingIndex);
        }
        const hit = mergeCandidate >= 0 ? content.cellAt(mergeCandidate) : null;
        // Plain values: the drop runs after this handler returns, when the delegates
        // it came from may already be rebuilt.
        const target = hit ? { kind: hit.kind, url: hit.item.url || "", folderId: hit.item.folderId || "",
                               key: content.keyOf(hit) } : null;
        const moved = previewIndex >= 0;
        const order = searching ? null : content.currentOrder.slice();
        const hovered = fromFolder !== "" && !out ? folderMemberIndexAt(dragX, dragY) : -1;
        const folderIndex = folderDragIndex >= 0 ? folderDragIndex : hovered;
        dragging = false;
        cellDragging = false;
        dragFromFolder = "";
        dragKey = "";
        dragFolderId = "";
        mergeTimer.stop();
        mergeCandidate = -1;
        mergeSlot = -1;
        previewIndex = -1;
        pendingIndex = -1;
        folderDragIndex = -1;
        dragUrl = "";
        dragDecoration = "";
        layoutAnimOff.restart();

        Qt.callLater(() => {
            if (fromFolder !== "" && !out) {
                if (folderIndex >= 0)
                    moveInFolder(fromFolder, url, folderIndex);
            } else if (target) {
                mergeDrop(url, key, target, order);
            } else if (fromFolder !== "") {
                removeFromFolder(url);          // back on the home screen, in the gap
                if (order)
                    saveOrder(order);
            } else if (moved && order) {
                saveOrder(order);
            }
            unfoldUrl = "";
            if (fromFolder !== "" && out)
                closeFolder(true);
            content.relayout();
        });
    }

    // Abandon the drag in flight: nothing is committed and everything goes back where it
    // was. The DragHandler still owns the pointer until release, but updateDrag() and
    // finishDrag() ignore it once `dragging` is false.
    function cancelDrag() {
        if (!dragging)
            return;
        const fromFolder = dragFromFolder;
        const out = folderDragOut;
        dragging = false;
        cellDragging = false;
        dragFromFolder = "";
        dragKey = "";
        dragFolderId = "";
        mergeTimer.stop();
        reorderTimer.stop();
        mergeCandidate = -1;
        mergeSlot = -1;
        previewIndex = -1;
        pendingIndex = -1;
        folderDragIndex = -1;
        unfoldUrl = "";
        dragUrl = "";
        dragDecoration = "";
        layoutAnimOff.restart();               // cells glide back, then animation switches off
        content.relayout();
        if (fromFolder !== "" && out) {
            // The folder had collapsed as the icon left it: grow it back with the app inside.
            folderDragOut = false;
            folderDragOutAnim.stop();
            folderOpenAnim.restart();
        }
    }

    // Dropped onto an app (new folder in its place) or a folder (added to it).
    function mergeDrop(url, key, target, order) {
        const list = folderList.map(f => ({ id: f.id, name: f.name, apps: f.apps.filter(u => u !== url) }));
        let next = order ? order.filter(k => k !== key) : null;
        const into = target.kind === "folder" ? target.folderId
                                              : (folderOf(target.url) ? folderOf(target.url).id : "");
        if (into !== "") {
            const f = list.find(x => x.id === into);
            if (!f)
                return;
            f.apps.push(url);
        } else {
            if (target.url === url)
                return;
            const nf = { id: newFolderId(), name: folderNameFor([target.url, url]), apps: [target.url, url] };
            list.push(nf);
            if (next)
                next = next.map(k => k === target.key ? "f:" + nf.id : k);
        }
        commitFolders(list.filter(f => f.apps.length > 0));
        if (next)
            saveOrder(next);
    }

    // Rearranging inside an open folder.
    function moveInFolder(folderId, url, index) {
        commitFolders(folderList.map(f => {
            if (f.id !== folderId)
                return f;
            const rest = f.apps.filter(u => u !== url);
            rest.splice(Math.min(index, rest.length), 0, url);
            return { id: f.id, name: f.name, apps: rest };
        }));
    }

    function folderMemberIndexAt(x, y) {
        for (let i = 0; i < folderPages.count; ++i) {
            const pg = folderPages.itemAt(i);
            if (pg && pg.current)
                return pg.indexAt(x, y);
        }
        return -1;
    }

    function folderTileFor(id) {
        for (let i = 0; i < folderTiles.count; ++i) {
            const f = folderTiles.itemAt(i);
            if (f && f.folderId === id)
                return f;
        }
        return null;
    }

    function openFolder(id) {
        folderCloseAnim.stop();
        folderDragOutAnim.stop();
        const tile = folderTileFor(id);
        folderOrigin = (tile && tile.visible)
                ? tile.mapToItem(content, tile.width / 2, 4 + iconSize / 2)
                : Qt.point(content.width / 2, content.height / 2);
        if (openFolderId !== id) {
            folderProgress = 0;
            openFolderId = id;
        }
        folderDragOut = false;
        folderOpenAnim.restart();
    }

    // Animated by default; immediate when the launchpad is hidden or after a drop.
    function closeFolder(immediate) {
        renameFocus = false;
        // Leaving a folder ends jiggle mode too: one click outside it should stop the
        // wiggle, rather than needing a second click on the home screen.
        editMode = false;
        armedItem = null;
        folderOpenAnim.stop();
        if (openFolderId === "")
            return;
        if (immediate === true || !launchpad.visible) {
            folderCloseAnim.stop();
            openFolderId = "";                  // onOpenFolderIdChanged resets progress
            return;
        }
        folderCloseAnim.restart();
    }

    // Open the folder and put the cursor in its name.
    function renameFolderStart(id) {
        openFolder(id);
        renameFocus = true;
    }

    // The global shortcut emits Plasmoid.activated(); open the overlay instead of a popup.
    activationTogglesExpanded: false
    Connections {
        target: Plasmoid
        function onActivated() { launchpad.toggle(); }
    }

    compactRepresentation: MouseArea {
        id: compactArea
        hoverEnabled: true
        Layout.minimumWidth: height
        Layout.preferredWidth: height
        onClicked: launchpad.toggle()

        // Same footprint as the icontasks icons next to it in the dock.
        Kirigami.Icon {
            // Kirigami snaps icons to standard sizes (32/48/64) unless told not to; match the
            // ~40px visible tiles that icontasks draws next to it.
            roundToIconSize: false
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -3
            width: Math.round(Math.min(parent.width, parent.height) * 0.88)
            height: width
            source: "cupertino-launchpad"
            active: compactArea.containsMouse
        }
    }

    // Required by the applet contract when compactRepresentation is set; the overlay is a separate window.
    fullRepresentation: Item {}
    // Plasma may still expand the applet (shortcut/activation); never show the empty popup.
    onExpandedChanged: () => { if (root.expanded) root.expanded = false; }

    // RootModel row 0 is "All Applications" when every other top-level entry is off;
    // showAllAppsCategorized: false makes it one flat alphabetical list (no letter sections).
    Kicker.RootModel {
        id: rootModel
        autoPopulate: false
        appletInterface: root
        appNameFormat: 0
        flat: true
        sorted: true
        showSeparators: false
        showRootSeparator: false
        showAllApps: true
        showAllAppsCategorized: false
        showTopLevelItems: false
        showRecentApps: false
        showRecentDocs: false
        showRecentFolders: false
        onRefreshed: root.allApps = rootModel.count > 0 ? rootModel.modelForRow(0) : null
        Component.onCompleted: refresh()
    }
    property var allApps: null

    // ---- Context menu -------------------------------------------------------------
    // Built per right-click from the model's own action list (desktop-file jump-list
    // actions, Pin to Task Manager, Add to Desktop, Edit Application, Uninstall, ...).
    // PlasmaExtras.Menu is a QMenu, so it is drawn by the Kvantum kit menu style.
    property int menuRow: -1          // cell kept "popped" while its menu is open
    property PlasmaExtras.Menu contextMenu: null

    function openContextMenu(cell: Item, x: real, y: real, row: int, actions: var, url: var): void {
        if (contextMenu)
            contextMenu.destroy();
        contextMenu = menuComponent.createObject(root, { visualParent: cell });
        // No section title: Kvantum draws QMenu sections as an empty row.
        const items = [
            { text: i18n("Open"), icon: "media-playback-start", actionId: "", actionArgument: null },
            { text: i18n("Keep in Dock"), icon: "pin", actionId: "_cupertino_keep_in_dock", actionArgument: String(url) },
            { type: "separator" },
        ].concat(actions || []);

        if (url) {
            const appUrl = String(url);
            const owner = root.folderOf(appUrl);
            const groupItems = [{ type: "separator" }];
            if (owner) {
                groupItems.push({ text: i18n("Remove from “%1”", owner.name), icon: "list-remove",
                                  actionId: "_cupertino_remove_from_folder", actionArgument: appUrl });
            } else {
                groupItems.push({ text: i18n("New Folder"), icon: "folder-new",
                                  actionId: "_cupertino_new_folder", actionArgument: appUrl });
            }
            const others = root.folderList.filter(f => !owner || f.id !== owner.id);
            if (others.length > 0) {
                groupItems.push({
                    text: i18n("Move to Folder"), icon: "folder-move",
                    subActions: others.map(f => ({
                        text: f.name, icon: "folder", actionId: "_cupertino_move_to_folder",
                        actionArgument: JSON.stringify({ url: appUrl, folder: f.id }),
                    })),
                });
            }
            items.push.apply(items, groupItems);
        }

        fillMenu(contextMenu, items, row);
        menuRow = row;
        contextMenu.open(x, y);
    }

    function fillMenu(menu, items, row): void {
        items.forEach(actionItem => {
            if (actionItem.subActions) {
                const sub = submenuItemComponent.createObject(menu, { actionItem });
                fillMenu(sub.submenu, actionItem.subActions, row);
            } else {
                menuItemComponent.createObject(menu, { actionItem, row });
            }
        });
    }

    function runAction(row: int, actionId: string, actionArgument: var): void {
        if (actionId === "_cupertino_keep_in_dock") {
            // Pins the .desktop entry as a launcher in the dock's task manager (same panel).
            const path = String(actionArgument).replace(/^file:\/\//, "");
            containmentInterface.addLauncher(root, Kicker.ContainmentInterface.TaskManager, path);
            return;
        }
        if (actionId === "_cupertino_remove_from_folder") {
            root.removeFromFolder(String(actionArgument));
            return;
        }
        if (actionId === "_cupertino_move_to_folder") {
            const moved = JSON.parse(String(actionArgument));
            root.moveToFolder(moved.url, moved.folder);
            return;
        }
        if (actionId === "_cupertino_new_folder") {
            root.createFolderWith(String(actionArgument));
            return;
        }
        if (actionId === "_cupertino_rename_folder") {
            root.renameFolderStart(String(actionArgument));
            return;
        }
        if (actionId === "_cupertino_ungroup") {
            root.ungroup(String(actionArgument));
            return;
        }
        if (actionId === "_cupertino_group_vendor") {
            root.autoGroup();
            return;
        }
        if (actionId === "_cupertino_ungroup_all") {
            root.ungroupAll();
            return;
        }
        if (row < 0)
            return;
        // trigger() returns true when the action asks the launcher to close (launches do).
        const close = root.allApps.trigger(row, actionId, actionArgument);
        if (actionId === "" || close)
            launchpad.visible = false;
    }

    // Right-click on a folder tile.
    function openFolderMenu(visualParent: Item, x: real, y: real, folderId: string): void {
        if (contextMenu)
            contextMenu.destroy();
        contextMenu = menuComponent.createObject(root, { visualParent: visualParent });
        fillMenu(contextMenu, [
            { text: i18n("Rename Folder"), icon: "edit-rename", actionId: "_cupertino_rename_folder",
              actionArgument: folderId },
            { text: i18n("Ungroup"), icon: "edit-delete", actionId: "_cupertino_ungroup",
              actionArgument: folderId },
        ], -1);
        contextMenu.open(x, y);
    }

    // Right-click on empty space.
    function openBackgroundMenu(visualParent: Item, x: real, y: real): void {
        if (contextMenu)
            contextMenu.destroy();
        contextMenu = menuComponent.createObject(root, { visualParent: visualParent });
        fillMenu(contextMenu, [
            { text: i18n("Auto-Group Apps"), icon: "folder-new", actionId: "_cupertino_group_vendor",
              actionArgument: null },
            { text: i18n("Ungroup All Folders"), icon: "edit-delete", actionId: "_cupertino_ungroup_all",
              actionArgument: null },
        ], -1);
        contextMenu.open(x, y);
    }

    // Not a singleton: methods are only callable on an instance.
    Kicker.ContainmentInterface {
        id: containmentInterface
    }

    Component {
        id: menuComponent
        PlasmaExtras.Menu {
            onStatusChanged: {
                if (status === PlasmaExtras.Menu.Closed)
                    root.menuRow = -1;
            }
        }
    }
    Component {
        id: menuItemComponent
        PlasmaExtras.MenuItem {
            required property var actionItem
            required property int row
            text: actionItem.text ?? ""
            enabled: actionItem.type !== "title" && (actionItem.enabled ?? true)
            separator: actionItem.type === "separator"
            section: actionItem.type === "title"
            icon: actionItem.icon ?? null
            checkable: actionItem.checkable ?? false
            checked: actionItem.checked ?? false
            onClicked: root.runAction(row, actionItem.actionId ?? "", actionItem.actionArgument)
        }
    }
    Component {
        id: submenuItemComponent
        PlasmaExtras.MenuItem {
            id: submenuItem
            required property var actionItem
            text: actionItem.text ?? ""
            icon: actionItem.icon ?? null
            readonly property PlasmaExtras.Menu submenu: PlasmaExtras.Menu {
                visualParent: submenuItem.action
            }
        }
    }

    Kicker.DashboardWindow {
        id: launchpad
        visualParent: root
        // Keys are routed to one proxy item; while a folder name is being edited
        // that must be the name field, otherwise typing would hit the search box.
        keyEventProxy: (root.openFolderId !== "" && folderNameField.activeFocus)
                       ? folderNameField : searchField
        backgroundColor: "transparent"
        // Escape unwinds one layer per press: rearranging (drag + jiggle), then the open
        // folder, then the launchpad itself.
        onKeyEscapePressed: {
            if (root.dragging || root.editMode) {
                // Leaves rearranging entirely: a drag in flight is abandoned, the wiggle stops.
                root.cancelDrag();
                root.editMode = false;
                root.armedItem = null;
            } else if (root.openFolderId !== "") {
                root.closeFolder();
            } else {
                launchpad.visible = false;
            }
        }

        onVisibleChanged: {
            if (visible) {
                searchField.clear();
                content.page = 0;
                content.settle(false);
                searchField.forceActiveFocus();
            } else {
                root.closeFolder(true);
                root.editMode = false;
                root.dragging = false;
                root.cellDragging = false;
                root.dragFromFolder = "";
                root.dragKey = "";
                root.dragFolderId = "";
                root.previewIndex = -1;
                root.mergeSlot = -1;
                root.unfoldUrl = "";
                root.animateLayout = false;
                root.armedItem = null;
            }
        }

        // After each frame, load one more row of icons until every app is realised; the
        // newly loaded icons schedule the next frame, so this walks through the grid
        // without blocking the opening frame.
        onFrameSwapped: {
            if (visible && content.warmSlots < content.visibleCount)
                content.warmSlots += root.cols;
        }

        mainItem: Item {
            id: content
            // DashboardWindow does not size mainItem; without this every page collapses to x=0.
            anchors.fill: parent

            property int visibleCount: 0
            readonly property int pageCount: Math.max(1, Math.ceil(visibleCount / root.perPage))
            readonly property int gridTop: Math.max(140, Math.round((height - root.rows * root.cellH) / 2) - 16)
            property int page: 0

            // Rasterising every app icon (Kirigami.Icon does it on source change, whether
            // or not the item is visible) before the first frame took ~1 s with a few
            // hundred apps. Icons load when their page is on screen, or row by row after
            // the overlay is up (warmSlots); once loaded they stay loaded for later opens.
            readonly property real pagePos: -strip.x / Math.max(1, width)
            readonly property int firstShown: Math.floor(pagePos)
            readonly property int lastShown: Math.ceil(pagePos)
            property int warmSlots: 0

            function setPage(p) {
                page = Math.max(0, Math.min(p, pageCount - 1));
            }

            // Strip position is driven imperatively so a released drag glides on from wherever
            // the pointer left it instead of jumping back to a binding.
            function settle(animated = true) {
                const to = -page * width;
                slide.stop();
                if (!animated || !launchpad.visible) {
                    strip.x = to;
                    return;
                }
                const dist = Math.abs(strip.x - to);
                if (dist < 0.5) {
                    strip.x = to;
                    return;
                }
                // Longer travel takes a little longer; a short remaining hop stays snappy.
                slide.duration = Math.round(Math.max(200, Math.min(460, dist / Math.max(1, width) * 520)));
                slide.to = to;
                slide.start();
            }

            onPageChanged: settle()
            onWidthChanged: settle(false)
            Component.onCompleted: settle(false)

            NumberAnimation {
                id: slide
                target: strip
                property: "x"
                easing.type: Easing.OutCubic
            }

            // Home-screen order: the saved arrangement (orderList), folders not placed yet up
            // front, newly installed apps at the end; a dragged entry sits at previewIndex.
            // Folder members disappear into their tile. While searching, groups open up and
            // results sort alphabetically.
            property var currentOrder: []

            function relayout() {
                const q = searchField.text.trim().toLowerCase();
                const searching = q !== "";
                const entries = [];
                const tiles = (typeof folderTiles !== "undefined" && folderTiles) ? folderTiles : null;

                // url -> owning folder tile; members of a folder do not get their own slot.
                const folded = {};
                if (tiles) {
                    for (let i = 0; i < tiles.count; ++i) {
                        const f = tiles.itemAt(i);
                        if (!f)
                            continue;
                        f.slot = -1;
                        const folder = root.folderById(f.folderId);
                        if (folder) {
                            for (let j = 0; j < folder.apps.length; ++j)
                                folded[folder.apps[j]] = f;
                        }
                    }
                }

                for (let i = 0; i < apps.count; ++i) {
                    const d = apps.itemAt(i);
                    if (!d)
                        continue;
                    d.slot = -1;
                    const hiddenInFolder = !searching && folded[d.url] && d.url !== root.unfoldUrl;
                    const matches = !searching || d.name.toLowerCase().indexOf(q) !== -1;
                    if (!hiddenInFolder && matches)
                        entries.push({ key: "a:" + d.url, kind: "app", name: d.name.toLowerCase(), item: d });
                }

                if (tiles) {
                    for (let i = 0; i < tiles.count; ++i) {
                        const f = tiles.itemAt(i);
                        if (!f)
                            continue;
                        const show = searching
                                ? f.folderName.toLowerCase().indexOf(q) !== -1
                                : root.folderItems(root.folderById(f.folderId)).length > 0;
                        if (show)
                            entries.push({ key: "f:" + f.folderId, kind: "folder",
                                           name: f.folderName.toLowerCase(), item: f });
                    }
                }

                const byName = (a, b) => a.name < b.name ? -1 : (a.name > b.name ? 1 : 0);
                let ordered;
                if (searching) {
                    ordered = entries.sort((a, b) => a.kind !== b.kind ? (a.kind === "folder" ? -1 : 1)
                                                                       : byName(a, b));
                } else {
                    const rank = {};
                    root.orderList.forEach((k, i) => rank[k] = i);
                    const placed = entries.filter(e => rank[e.key] !== undefined)
                                          .sort((a, b) => rank[a.key] - rank[b.key]);
                    const newFolders = entries.filter(e => rank[e.key] === undefined && e.kind === "folder")
                                              .sort(byName);
                    const newApps = entries.filter(e => rank[e.key] === undefined && e.kind === "app")
                                           .sort(byName);
                    ordered = newFolders.concat(placed, newApps);
                    if (root.dragKey !== "" && root.previewIndex >= 0) {
                        const from = ordered.findIndex(e => e.key === root.dragKey);
                        if (from >= 0) {
                            const movedEntry = ordered.splice(from, 1)[0];
                            ordered.splice(Math.min(root.previewIndex, ordered.length), 0, movedEntry);
                        }
                    }
                }
                for (let i = 0; i < ordered.length; ++i)
                    ordered[i].item.slot = i;
                currentOrder = ordered.map(e => e.key);

                visibleCount = ordered.length;
                if (page >= pageCount)
                    page = pageCount - 1;
            }

            function keyOf(hit) {
                return hit.kind === "folder" ? "f:" + hit.item.folderId : "a:" + hit.item.url;
            }

            // Pointer over the icon itself (not its label or the gap around it).
            function inIconZone(px, py) {
                const gx = px - Math.round((width - root.cols * root.cellW) / 2);
                const gy = py - gridTop;
                if (gx < 0 || gy < 0)
                    return false;
                const lx = gx % root.cellW;
                const ly = gy % root.cellH;
                const ix = (root.cellW - root.iconSize) / 2;
                const m = 6;
                return lx > ix + m && lx < ix + root.iconSize - m && ly > 4 + m && ly < 4 + root.iconSize - m;
            }

            function cellAt(slot) {
                if (slot < 0)
                    return null;
                for (let i = 0; i < apps.count; ++i) {
                    const d = apps.itemAt(i);
                    if (d && d.slot === slot)
                        return { kind: "app", item: d };
                }
                if (typeof folderTiles !== "undefined" && folderTiles) {
                    for (let i = 0; i < folderTiles.count; ++i) {
                        const f = folderTiles.itemAt(i);
                        if (f && f.slot === slot)
                            return { kind: "folder", item: f };
                    }
                }
                return null;
            }

            // Cell under a point in content coordinates (used to resolve drag-and-drop).
            function slotAt(px, py) {
                const gx = px - Math.round((width - root.cols * root.cellW) / 2);
                const gy = py - gridTop;
                if (gx < 0 || gy < 0)
                    return -1;
                const col = Math.floor(gx / root.cellW);
                const row = Math.floor(gy / root.cellH);
                if (col >= root.cols || row >= root.rows)
                    return -1;
                return page * root.perPage + row * root.cols + col;
            }

            function launchFirst() {
                if (root.openFolderId !== "") {
                    const items = root.folderItems(root.folderById(root.openFolderId));
                    if (items.length > 0) {
                        root.allApps.trigger(items[0].row, "", null);
                        launchpad.visible = false;
                    }
                    return;
                }
                for (let i = 0; i < apps.count; ++i) {
                    const d = apps.itemAt(i);
                    if (d && d.slot === 0) {
                        root.allApps.trigger(d.row, "", null);
                        launchpad.visible = false;
                        return;
                    }
                }
                if (typeof folderTiles !== "undefined" && folderTiles) {
                    for (let i = 0; i < folderTiles.count; ++i) {
                        const f = folderTiles.itemAt(i);
                        if (f && f.slot === 0) {
                            root.openFolder(f.folderId);
                            return;
                        }
                    }
                }
            }

            // Background: a plain click on empty space closes. Icon cells sit above it and
            // handle their own taps; a drag cancels both taps (DragThreshold policy).
            Rectangle {
                anchors.fill: parent
                color: root.overlayColor
                opacity: root.overlayOpacity

                TapHandler {
                    // Handlers on items under the backdrop still see the same click, so
                    // decide after the whole event: cells and the Done pill set the flag.
                    onPressedChanged: if (pressed) root.uiTapHandled = false
                    onTapped: eventPoint => {
                        if (root.openFolderId !== "")
                            return;
                        Qt.callLater(() => {
                            if (root.uiTapHandled)
                                return;
                            if (root.editMode) {
                                root.editMode = false;
                                return;
                            }
                            if (!content.cellAt(content.slotAt(eventPoint.position.x, eventPoint.position.y)))
                                launchpad.visible = false;
                        });
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: eventPoint => {
                        if (root.openFolderId !== "")
                            return;
                        if (content.cellAt(content.slotAt(eventPoint.position.x, eventPoint.position.y)))
                            return;
                        root.openBackgroundMenu(content, eventPoint.position.x, eventPoint.position.y);
                    }
                }
            }

            // One DragHandler on the content item for every grid drag, so a swipe that starts
            // on an icon still pages. After a long press arms an icon (root.armedItem) the
            // same press drags that icon instead. Paging: the strip tracks the pointer 1:1
            // (rubber-banding past the ends) and on release glides to the chosen page.
            DragHandler {
                id: pageDrag
                enabled: root.openFolderId === ""
                property bool iconDrag: false
                property real startX: 0
                property int startPage: 0
                property real dx: 0
                property real vx: 0
                target: null
                xAxis.enabled: true
                yAxis.enabled: root.armedItem !== null
                dragThreshold: root.armedItem !== null ? 2 : Qt.styleHints.startDragDistance
                grabPermissions: PointerHandler.CanTakeOverFromHandlersOfDifferentType
                                 | PointerHandler.CanTakeOverFromItems
                onTranslationChanged: {
                    if (!active)
                        return;
                    if (iconDrag) {
                        root.updateDrag(centroid.scenePosition);
                        return;
                    }
                    dx = translation.x;
                    vx = centroid.velocity.x;
                    const minX = -(content.pageCount - 1) * content.width;
                    let x = startX + dx;
                    if (x > 0)
                        x = x / 3;
                    else if (x < minX)
                        x = minX + (x - minX) / 3;
                    strip.x = x;
                }
                onActiveChanged: {
                    if (active) {
                        const it = root.armedItem;
                        iconDrag = it !== null;
                        if (iconDrag) {
                            const isFolder = it.folderId !== undefined;
                            root.startDrag(it, isFolder ? "" : it.url, isFolder ? "" : it.decoration, "",
                                           isFolder ? "f:" + it.folderId : "a:" + it.url);
                            root.updateDrag(centroid.scenePosition);
                            return;
                        }
                        slide.stop();
                        startX = strip.x;
                        startPage = content.page;
                        dx = 0;
                        vx = 0;
                        return;
                    }
                    if (iconDrag) {
                        iconDrag = false;
                        root.armedItem = null;
                        root.finishDrag();
                        return;
                    }
                    // translation is already reset here, so use the tracked dx/vx.
                    const flick = Math.abs(vx) > 500;
                    let target = startPage;
                    if (dx < -content.width * 0.18 || (flick && vx < 0 && dx < -12))
                        target = startPage + 1;
                    else if (dx > content.width * 0.18 || (flick && vx > 0 && dx > 12))
                        target = startPage - 1;
                    const before = content.page;
                    content.setPage(target);
                    if (content.page === before)
                        content.settle(); // same page: glide back from the release point
                }
            }

            // Mouse wheel, touchpad two-finger scroll (vertical or horizontal). Touchpads send
            // many tiny deltas, so accumulate to one notch and ignore the inertial tail.
            WheelHandler {
                id: wheel
                enabled: root.openFolderId === ""
                property real acc: 0
                property bool locked: false
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    let d = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                            ? event.angleDelta.x : event.angleDelta.y;
                    if (d === 0)
                        d = (Math.abs(event.pixelDelta.x) > Math.abs(event.pixelDelta.y)
                             ? event.pixelDelta.x : event.pixelDelta.y) * 2;
                    wheelIdle.restart();
                    if (locked)
                        return;
                    acc += d;
                    if (Math.abs(acc) >= 120) {
                        content.setPage(content.page + (acc < 0 ? 1 : -1));
                        acc = 0;
                        locked = true;
                    }
                }
            }
            Timer {
                id: wheelIdle
                interval: 220
                onTriggered: {
                    wheel.acc = 0;
                    wheel.locked = false;
                }
            }

            QQC2.TextField {
                id: searchField
                x: Math.round((content.width - width) / 2)
                y: 64
                width: 280
                height: 32
                placeholderText: i18n("Search")
                color: root.textColor
                placeholderTextColor: root.tertiaryColor
                font.pixelSize: 13
                leftPadding: 34
                rightPadding: 12
                verticalAlignment: TextInput.AlignVCenter
                background: Rectangle {
                    radius: 8
                    color: root.fieldColor
                    Kirigami.Icon {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14
                        height: 14
                        source: "search"
                        color: root.secondaryColor
                    }
                }
                onTextChanged: {
                    content.page = 0;
                    content.relayout();
                }
                onAccepted: content.launchFirst()
                // All keys arrive here (keyEventProxy). With an empty query, ←/→ and
                // PgUp/PgDn page; otherwise they move the text cursor as usual.
                Keys.onPressed: event => {
                    const empty = text.length === 0 && root.openFolderId === "";
                    if ((event.key === Qt.Key_Right && empty) || event.key === Qt.Key_PageDown) {
                        content.setPage(content.page + 1);
                        event.accepted = true;
                    } else if ((event.key === Qt.Key_Left && empty) || event.key === Qt.Key_PageUp) {
                        content.setPage(content.page - 1);
                        event.accepted = true;
                    }
                }
            }

            // Pages slide as one strip; each app cell is placed by its slot.
            Item {
                id: strip
                width: content.width
                height: content.height
                // x is owned by content.settle()/pageDrag (no binding, see above).
                Behavior on opacity {
                    NumberAnimation {
                        duration: 180
                    }
                }
                Behavior on scale {
                    NumberAnimation {
                        duration: 220
                        easing.type: Easing.OutCubic
                    }
                }

                Repeater {
                    id: apps
                    model: root.allApps
                    onCountChanged: Qt.callLater(content.relayout)

                    delegate: Item {
                        id: cell
                        property int slot: -1
                        readonly property int row: index
                        readonly property string name: model.display ?? ""
                        readonly property string url: model.url ? String(model.url) : ""
                        readonly property string decoration: model.decoration ?? ""
                        readonly property int pageIdx: slot < 0 ? 0 : Math.floor(slot / root.perPage)
                        readonly property int local: slot < 0 ? 0 : slot % root.perPage

                        width: root.cellW
                        height: root.cellH
                        x: pageIdx * content.width + (content.width - root.cols * root.cellW) / 2 + (local % root.cols) * root.cellW
                        y: content.gridTop + Math.floor(local / root.cols) * root.cellH
                        Behavior on x {
                            enabled: root.animateLayout
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }
                        Behavior on y {
                            enabled: root.animateLayout
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }
                        readonly property bool onScreen: slot >= 0 && pageIdx >= content.firstShown
                                                         && pageIdx <= content.lastShown
                        readonly property bool wanted: onScreen || (slot >= 0 && slot < content.warmSlots)
                        property bool loaded: false
                        onWantedChanged: if (wanted) loaded = true
                        visible: slot >= 0 && (onScreen || loaded)

                        Component.onCompleted: {
                            if (wanted)
                                loaded = true;
                            Qt.callLater(content.relayout);
                        }

                        // Hover "pop": spring scale with a little overshoot, a 4px lift and a
                        // deeper shadow. Suppressed while the grid is being dragged.
                        HoverHandler {
                            id: hover
                        }
                        readonly property bool popped: root.gridInteractive
                                                       && (hover.hovered && !pageDrag.active
                                                           || root.menuRow === cell.row)
                        // Drop target under a dragged icon swells; the picked-up icon dims.
                        readonly property bool dropHover: root.dragging && slot >= 0 && slot === root.mergeSlot
                        // The dragged app leaves a gap where it will land.
                        opacity: root.dragging && root.dragKey === "a:" + url ? 0 : 1
                        Behavior on opacity {
                            NumberAnimation { duration: 140 }
                        }

                        Kirigami.Icon {
                            id: appIcon
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 4
                            width: root.iconSize
                            height: width
                            source: cell.loaded ? model.decoration : ""
                            scale: tap.pressed ? 0.93 : (cell.dropHover ? 1.22 : (cell.popped ? 1.1 : 1.0))
                            SequentialAnimation on rotation {
                                id: appUprightAnim
                                running: root.editMode && cell.onScreen
                                loops: Animation.Infinite
                                // A stopped animation leaves its last value behind: ease back to upright.
                                onRunningChanged: {
                                    if (running)
                                        appUpright.stop();
                                    else
                                        appUpright.restart();
                                }
                                NumberAnimation { to: 1.4; duration: 110; easing.type: Easing.InOutSine }
                                NumberAnimation { to: -1.4; duration: 170; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 0; duration: 110; easing.type: Easing.InOutSine }
                            }
                            NumberAnimation {
                                id: appUpright
                                target: appIcon
                                property: "rotation"
                                to: 0
                                duration: 160
                                easing.type: Easing.OutCubic
                            }

                            Behavior on scale {
                                SpringAnimation {
                                    spring: 4.5
                                    damping: 0.3
                                    epsilon: 0.001
                                }
                            }
                            transform: Translate {
                                y: cell.popped ? -4 : 0
                                Behavior on y {
                                    SpringAnimation {
                                        spring: 4.5
                                        damping: 0.32
                                        epsilon: 0.05
                                    }
                                }
                            }
                            layer.enabled: true
                            layer.effect: MultiEffect {
                                shadowEnabled: true
                                shadowColor: "#000000"
                                shadowOpacity: (root.dark ? 0.32 : 0.22) + (cell.popped ? 0.1 : 0)
                                shadowVerticalOffset: cell.popped ? 11 : 6
                                shadowBlur: cell.popped ? 0.8 : 0.5
                                Behavior on shadowOpacity {
                                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                }
                                Behavior on shadowVerticalOffset {
                                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                }
                                Behavior on shadowBlur {
                                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            anchors.top: appIcon.bottom
                            anchors.topMargin: 8
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width - 8
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            text: cell.name
                            color: root.textColor
                            font.pixelSize: 13
                        }

                        TapHandler {
                            id: tap
                            acceptedButtons: Qt.LeftButton
                            longPressThreshold: root.editMode ? 0.25 : 0.5
                            onTapped: {
                                if (!root.gridInteractive)
                                    return;
                                root.uiTapHandled = true;
                                root.allApps.trigger(cell.row, "", null);
                                launchpad.visible = false;
                            }
                            // Press and hold picks the icon up (and starts jiggle mode); a
                            // plain drag still swipes pages.
                            onLongPressed: {
                                if (!root.gridInteractive)
                                    return;
                                root.armedItem = cell;
                                root.editMode = true;
                            }
                            onPressedChanged: if (!pressed) Qt.callLater(() => { if (!pageDrag.iconDrag) root.armedItem = null; })
                        }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: eventPoint => root.gridInteractive && root.openContextMenu(cell, eventPoint.position.x,
                                eventPoint.position.y, cell.row, model.hasActionList ? model.actionList : [], model.url)
                        }
                    }
                }

                // One tile per folder; members are drawn as a 3x3 preview.
                Repeater {
                    id: folderTiles
                    model: root.folderList
                    onCountChanged: Qt.callLater(content.relayout)

                    delegate: Item {
                        id: folderCell
                        required property var modelData
                        readonly property string folderId: modelData.id
                        readonly property string folderName: modelData.name
                        readonly property var members: {
                            apps.count;          // re-resolve when apps appear or go away
                            root.folderList;     // ...and when membership changes
                            return root.folderItems(root.folderById(modelData.id));
                        }
                        property int slot: -1
                        readonly property int pageIdx: slot < 0 ? 0 : Math.floor(slot / root.perPage)
                        readonly property int local: slot < 0 ? 0 : slot % root.perPage
                        width: root.cellW
                        height: root.cellH
                        x: pageIdx * content.width + (content.width - root.cols * root.cellW) / 2 + (local % root.cols) * root.cellW
                        y: content.gridTop + Math.floor(local / root.cols) * root.cellH
                        Behavior on x {
                            enabled: root.animateLayout
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }
                        Behavior on y {
                            enabled: root.animateLayout
                            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                        }
                        readonly property bool onScreen: slot >= 0 && pageIdx >= content.firstShown
                                                         && pageIdx <= content.lastShown
                        readonly property bool wanted: onScreen || (slot >= 0 && slot < content.warmSlots)
                        property bool loaded: false
                        onWantedChanged: if (wanted) loaded = true
                        visible: slot >= 0 && (onScreen || loaded)

                        Component.onCompleted: {
                            if (wanted)
                                loaded = true;
                            Qt.callLater(content.relayout);
                        }

                        HoverHandler {
                            id: folderHover
                        }
                        readonly property bool popped: root.gridInteractive && folderHover.hovered
                                                       && !pageDrag.active
                        readonly property bool dropHover: root.dragging && slot >= 0 && slot === root.mergeSlot
                        opacity: root.dragging && root.dragFolderId === folderId ? 0 : 1
                        Behavior on opacity {
                            NumberAnimation { duration: 140 }
                        }

                        // Card + mini previews live in one wrapper so the whole folder
                        // pops, lifts and jiggles like an app icon.
                        Item {
                            id: folderVisual
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 4
                            width: root.iconSize
                            height: root.iconSize
                            scale: folderTap.pressed ? 0.93
                                   : (folderCell.dropHover ? 1.22 : (folderCell.popped ? 1.1 : 1.0))
                            // The open folder's tile fades while its panel is out.
                            opacity: root.openFolderId === folderCell.folderId
                                     ? 1 - 0.75 * Math.max(0, Math.min(1, root.folderProgress)) : 1
                            Behavior on scale {
                                SpringAnimation {
                                    spring: 4.5
                                    damping: 0.3
                                    epsilon: 0.001
                                }
                            }
                            transform: Translate {
                                y: folderCell.popped ? -4 : 0
                                Behavior on y {
                                    SpringAnimation {
                                        spring: 4.5
                                        damping: 0.32
                                        epsilon: 0.05
                                    }
                                }
                            }
                            SequentialAnimation on rotation {
                                id: folderUprightAnim
                                running: root.editMode && folderCell.onScreen
                                loops: Animation.Infinite
                                // A stopped animation leaves its last value behind: ease back to upright.
                                onRunningChanged: {
                                    if (running)
                                        folderUpright.stop();
                                    else
                                        folderUpright.restart();
                                }
                                NumberAnimation { to: 1.4; duration: 110; easing.type: Easing.InOutSine }
                                NumberAnimation { to: -1.4; duration: 170; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 0; duration: 110; easing.type: Easing.InOutSine }
                            }
                            NumberAnimation {
                                id: folderUpright
                                target: folderVisual
                                property: "rotation"
                                to: 0
                                duration: 160
                                easing.type: Easing.OutCubic
                            }

                            Rectangle {
                                id: folderBack
                                anchors.fill: parent
                                radius: 18
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: root.dark ? "#484C55" : "#F6F7FA" }
                                    GradientStop { position: 1.0; color: root.dark ? "#2E3138" : "#D5D8E0" }
                                }
                                border.width: 1
                                border.color: root.dark ? "#61666F" : "#C2C7D1"
                                layer.enabled: true
                                layer.effect: MultiEffect {
                                    shadowEnabled: true
                                    shadowColor: "#000000"
                                    shadowOpacity: (root.dark ? 0.32 : 0.22) + (folderCell.popped ? 0.1 : 0)
                                    shadowVerticalOffset: folderCell.popped ? 11 : 6
                                    shadowBlur: folderCell.popped ? 0.8 : 0.5
                                    Behavior on shadowOpacity {
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on shadowVerticalOffset {
                                        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on shadowBlur {
                                        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                    }
                                }
                            }

                            Grid {
                                anchors.centerIn: parent
                                columns: 3
                                spacing: 3

                                Repeater {
                                    model: Math.min(9, folderCell.members.length)

                                    delegate: Kirigami.Icon {
                                        required property int index
                                        width: 18
                                        height: 18
                                        source: folderCell.members[index] ? folderCell.members[index].decoration : ""
                                        layer.enabled: true
                                        layer.effect: MultiEffect {
                                            shadowEnabled: true
                                            shadowColor: "#000000"
                                            shadowOpacity: 0.3
                                            shadowVerticalOffset: 1.5
                                            shadowBlur: 0.25
                                        }
                                    }
                                }
                            }

                            // Member count: the clearest "this is a group, not an app" cue.
                            Rectangle {
                                width: Math.max(20, countLabel.implicitWidth + 10)
                                height: 18
                                radius: 9
                                x: parent.width - width + 5
                                y: -7
                                color: root.dark ? "#E8EBF1" : "#23262C"
                                opacity: 0.96

                                Text {
                                    id: countLabel
                                    anchors.centerIn: parent
                                    text: folderCell.members.length
                                    color: root.dark ? "#23262C" : "#F4F5F7"
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Text {
                            anchors.top: folderVisual.bottom
                            anchors.topMargin: 8
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width - 8
                            horizontalAlignment: Text.AlignHCenter
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            text: folderCell.folderName
                            color: root.textColor
                            font.pixelSize: 13
                        }

                        TapHandler {
                            id: folderTap
                            acceptedButtons: Qt.LeftButton
                            longPressThreshold: root.editMode ? 0.25 : 0.5
                            onTapped: {
                                if (!root.gridInteractive)
                                    return;
                                root.uiTapHandled = true;
                                root.openFolder(folderCell.folderId);
                            }
                            onLongPressed: {
                                if (!root.gridInteractive)
                                    return;
                                root.armedItem = folderCell;
                                root.editMode = true;
                            }
                            onPressedChanged: if (!pressed) Qt.callLater(() => { if (!pageDrag.iconDrag) root.armedItem = null; })
                        }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: eventPoint => root.gridInteractive && root.openFolderMenu(folderCell, eventPoint.position.x,
                                eventPoint.position.y, folderCell.folderId)
                        }
                    }
                }
            }

            // Page dots: current 0.9, others 0.35.
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                y: content.height - 96
                spacing: 10
                visible: content.pageCount > 1

                Repeater {
                    model: content.pageCount

                    Rectangle {
                        required property int index
                        width: 8
                        height: 8
                        radius: 4
                        color: root.textColor
                        opacity: index === content.page ? 0.9 : 0.35

                        TapHandler {
                            onTapped: content.setPage(parent.index)
                        }
                    }
                }
            }

            // Jiggle-mode exit.
            Rectangle {
                visible: root.editMode
                anchors.right: parent.right
                anchors.rightMargin: 28
                y: 56
                width: 84
                height: 32
                radius: 16
                color: root.dark ? "#3A3D44" : "#E7E9ED"

                Text {
                    anchors.centerIn: parent
                    text: i18n("Done")
                    color: root.textColor
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                TapHandler {
                    onTapped: {
                        root.uiTapHandled = true;
                        root.editMode = false;
                    }
                }
            }

            // Floating icon while an app is dragged (press and hold, then move).
            Kirigami.Icon {
                visible: root.dragging && root.dragFolderId === ""
                x: root.dragX - width / 2
                y: root.dragY - height / 2
                width: 64
                height: 64
                source: root.dragDecoration
                opacity: 0.92
                scale: 1.12
                z: 40                       // above the folder overlay while dragging out of it
            }

            // Floating folder while a folder tile is rearranged.
            Rectangle {
                visible: root.dragging && root.dragFolderId !== ""
                x: root.dragX - width / 2
                y: root.dragY - height / 2
                width: root.iconSize
                height: root.iconSize
                radius: 18
                scale: 1.12
                opacity: 0.95
                z: 40
                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.dark ? "#484C55" : "#F6F7FA" }
                    GradientStop { position: 1.0; color: root.dark ? "#2E3138" : "#D5D8E0" }
                }
                border.width: 1
                border.color: root.dark ? "#61666F" : "#C2C7D1"

                Grid {
                    anchors.centerIn: parent
                    columns: 3
                    spacing: 3

                    Repeater {
                        model: root.dragFolderId !== ""
                               ? root.folderItems(root.folderById(root.dragFolderId)).slice(0, 9) : []

                        delegate: Kirigami.Icon {
                            required property var modelData
                            width: 18
                            height: 18
                            source: modelData.decoration
                        }
                    }
                }
            }

            // Hold a dragged icon near the left/right edge to flip pages.
            Timer {
                interval: 650
                repeat: true
                running: root.dragging && (root.dragFromFolder === "" || root.folderDragOut)
                         && (root.dragX < 70 || root.dragX > content.width - 70)
                onTriggered: content.setPage(content.page + (root.dragX < 70 ? -1 : 1))
            }

            // iOS-style folder: tap a folder tile to open its contents in place.
            Item {
                id: folderOverlay
                anchors.fill: parent
                visible: root.openFolderId !== ""
                z: 30

                readonly property var folder: root.folderById(root.openFolderId)

                Connections {
                    target: root
                    function onOpenFolderIdChanged() {
                        folderNameField.text = folderOverlay.folder ? folderOverlay.folder.name : "";
                    }
                    function onRenameFocusChanged() {
                        if (root.renameFocus) {
                            folderNameField.forceActiveFocus();
                            folderNameField.selectAll();
                            root.renameFocus = false;
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                    opacity: 0.32 * Math.max(0, Math.min(1, root.folderProgress))

                    TapHandler {
                        onTapped: eventPoint => {
                            const p = eventPoint.position;
                            const origin = folderPanel.mapToItem(content, 0, 0);
                            if (p.x < origin.x || p.y < origin.y
                                    || p.x > origin.x + folderPanel.width
                                    || p.y > origin.y + folderPanel.height) {
                                root.uiTapHandled = true;
                                root.closeFolder();
                            }
                        }
                    }
                }

                Rectangle {
                    id: folderPanel
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 96, root.cols * root.cellW)
                    height: Math.min(parent.height - 150, 420)
                    radius: 28
                    color: root.dark ? "#2C2E33" : "#F4F5F7"
                    border.width: 1
                    border.color: root.dark ? "#3B3E44" : "#E2E4E8"
                    // Morphs out of (and back into) the folder tile: at 0 it is exactly the
                    // tile's size. No fade: content switching between opaque and translucent
                    // makes the scene graph rebuild its batches, which drops frames.
                    transform: Scale {
                        readonly property real x0: root.iconSize / Math.max(1, folderPanel.width)
                        readonly property real y0: root.iconSize / Math.max(1, folderPanel.height)
                        origin.x: root.folderOrigin.x - folderPanel.x
                        origin.y: root.folderOrigin.y - folderPanel.y
                        xScale: Math.max(0.02, x0 + (1 - x0) * root.folderProgress)
                        yScale: Math.max(0.02, y0 + (1 - y0) * root.folderProgress)
                    }

                    QQC2.TextField {
                        id: folderNameField
                        anchors.top: parent.top
                        anchors.topMargin: 16
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width - 48, 340)
                        text: folderOverlay.folder ? folderOverlay.folder.name : ""
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: 19
                        font.weight: Font.DemiBold
                        color: root.textColor
                        background: null
                        selectByMouse: true
                        onEditingFinished: root.renameFolder(root.openFolderId, text)
                    }

                    // One persistent page per folder: opening and closing only flip
                    // visibility, so nothing is built or torn down mid-animation.
                    Repeater {
                        id: folderPages
                        model: root.folderList

                        delegate: Flickable {
                            id: page
                            required property var modelData
                            readonly property bool current: modelData.id === root.openFolderId
                            // Cells are laid out by hand (see pageGrid) so a dragged member can
                            // glide to its new place; one place defines their size.
                            readonly property int cellW: 100
                            readonly property int cellH: 106
                            readonly property int cols: Math.max(3, Math.floor(width / cellW))
                            readonly property var items: {
                                apps.count;
                                return root.folderItems(modelData);
                            }
                            visible: current

                            // Member index under a point in content coordinates.
                            function indexAt(px, py) {
                                const q = pageGrid.mapFromItem(content, px, py);
                                if (q.x < 0 || q.y < 0 || q.x > pageGrid.width || q.y > pageGrid.height)
                                    return -1;
                                const col = Math.min(cols - 1, Math.floor(q.x / cellW));
                                const row = Math.floor(q.y / cellH);
                                return Math.min(items.length - 1, row * cols + col);
                            }

                            anchors.top: folderNameField.bottom
                            anchors.topMargin: 12
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            anchors.bottomMargin: 16
                            clip: true
                            contentHeight: pageGrid.height
                            // Only scroll when the folder overflows, and never under a dragged icon.
                            interactive: contentHeight > height && !root.cellDragging
                            boundsBehavior: Flickable.StopAtBounds

                            Item {
                                id: pageGrid
                                width: parent.width
                                height: Math.ceil(page.items.length / page.cols) * page.cellH

                                Repeater {
                                    model: page.items

                                    delegate: Item {
                                        id: memberCell
                                        required property var modelData
                                        required property int index
                                        readonly property var app: modelData
                                        property bool armed: false
                                        // While a member is dragged the others close the gap and this
                                        // cell takes its new place, so the drop is visible beforehand.
                                        readonly property bool reordering: root.dragFromFolder === page.modelData.id
                                                                           && root.dragUrl !== ""
                                        readonly property int srcIndex: {
                                            if (!reordering)
                                                return -1;
                                            for (let i = 0; i < page.items.length; ++i)
                                                if (page.items[i].url === root.dragUrl)
                                                    return i;
                                            return -1;
                                        }
                                        readonly property bool dragged: reordering && srcIndex === index
                                        readonly property int displayIndex: {
                                            const src = srcIndex;
                                            const dst = root.folderDragIndex;
                                            if (src < 0 || dst < 0)
                                                return index;
                                            if (index === src)
                                                return dst;
                                            if (src < dst)
                                                return (index > src && index <= dst) ? index - 1 : index;
                                            return (index >= dst && index < src) ? index + 1 : index;
                                        }
                                        width: page.cellW
                                        height: page.cellH
                                        x: (displayIndex % page.cols) * page.cellW
                                        y: Math.floor(displayIndex / page.cols) * page.cellH
                                        z: dragged ? 2 : 0
                                        Behavior on x {
                                            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                                        }
                                        Behavior on y {
                                            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                                        }
                                        // Staggered pop-in that rides the panel's spring (scale only, see
                                        // the panel's note on opacity).
                                        readonly property real appear: Math.max(0, Math.min(1,
                                                root.folderProgress * 1.5 - index * 0.03))
                                        scale: 0.55 + 0.45 * appear
                                        opacity: dragged ? 0 : 1

                                        HoverHandler {
                                            id: memberHover
                                        }

                                        readonly property bool popped: memberHover.hovered

                                        Kirigami.Icon {
                                            id: memberIcon
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: 5
                                            width: 64
                                            height: 64
                                            source: memberCell.app ? memberCell.app.decoration : ""
                                            SequentialAnimation on rotation {
                                                id: memberUprightAnim
                                                running: root.editMode && page.current && folderOverlay.visible
                                                loops: Animation.Infinite
                                                // A stopped animation leaves its last value behind: ease back to upright.
                                                onRunningChanged: {
                                                    if (running)
                                                        memberUpright.stop();
                                                    else
                                                        memberUpright.restart();
                                                }
                                                NumberAnimation { to: 1.4; duration: 110; easing.type: Easing.InOutSine }
                                                NumberAnimation { to: -1.4; duration: 170; easing.type: Easing.InOutSine }
                                                NumberAnimation { to: 0; duration: 110; easing.type: Easing.InOutSine }
                                            }
                                            NumberAnimation {
                                                id: memberUpright
                                                target: memberIcon
                                                property: "rotation"
                                                to: 0
                                                duration: 160
                                                easing.type: Easing.OutCubic
                                            }
                                            scale: memberTap.pressed ? 0.93 : (memberCell.popped ? 1.1 : 1.0)
                                            Behavior on scale {
                                                SpringAnimation {
                                                    spring: 4.5
                                                    damping: 0.3
                                                    epsilon: 0.001
                                                }
                                            }
                                            transform: Translate {
                                                y: memberCell.popped ? -4 : 0
                                                Behavior on y {
                                                    SpringAnimation {
                                                        spring: 4.5
                                                        damping: 0.32
                                                        epsilon: 0.05
                                                    }
                                                }
                                            }
                                            layer.enabled: true
                                            layer.effect: MultiEffect {
                                                shadowEnabled: true
                                                shadowColor: "#000000"
                                                shadowOpacity: memberCell.popped ? 0.4 : 0.3
                                                shadowVerticalOffset: memberCell.popped ? 8 : 4
                                                shadowBlur: memberCell.popped ? 0.7 : 0.45
                                                Behavior on shadowOpacity {
                                                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                                }
                                                Behavior on shadowVerticalOffset {
                                                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                                                }
                                                Behavior on shadowBlur {
                                                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                                                }
                                            }
                                        }

                                        Text {
                                            anchors.top: memberIcon.bottom
                                            anchors.topMargin: 6
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: parent.width - 6
                                            horizontalAlignment: Text.AlignHCenter
                                            maximumLineCount: 2
                                            wrapMode: Text.Wrap
                                            elide: Text.ElideRight
                                            text: memberCell.app ? memberCell.app.name : ""
                                            color: root.textColor
                                            font.pixelSize: 13
                                        }

                                        TapHandler {
                                            id: memberTap
                                            longPressThreshold: root.editMode ? 0.25 : 0.5
                                            onLongPressed: {
                                                memberCell.armed = true;
                                                root.editMode = true;
                                            }
                                            onPressedChanged: if (!pressed) Qt.callLater(() => { if (!memberDrag.active) memberCell.armed = false; })
                                            onTapped: {
                                                if (!memberCell.app)
                                                    return;
                                                root.allApps.trigger(memberCell.app.row, "", null);
                                                launchpad.visible = false;
                                            }
                                        }
                                        DragHandler {
                                            id: memberDrag
                                            target: null
                                            dragThreshold: memberCell.armed ? 2 : 100000
                                            onActiveTranslationChanged: {
                                                if (active)
                                                    root.updateDrag(memberDrag.centroid.scenePosition);
                                            }
                                            onActiveChanged: {
                                                if (active && memberCell.app) {
                                                    root.startDrag(memberCell, memberCell.app.url, memberCell.app.decoration,
                                                                   root.openFolderId, "a:" + memberCell.app.url);
                                                } else if (!active) {
                                                    memberCell.armed = false;
                                                    root.finishDrag();
                                                }
                                            }
                                        }
                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: eventPoint => {
                                                if (!memberCell.app)
                                                    return;
                                                root.openContextMenu(memberCell, eventPoint.position.x,
                                                    eventPoint.position.y, memberCell.app.row, [],
                                                    memberCell.app.url);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
