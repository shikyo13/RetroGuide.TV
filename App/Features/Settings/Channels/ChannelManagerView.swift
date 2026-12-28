import RetroGuideKit
import SwiftUI

/// Every channel in one list: find one, show only favorites or hidden ones,
/// and star or hide a channel from its row. A row opens the channel's page.
struct ChannelManagerView: View {
    private enum Filter: Hashable {
        case all, favorites, hidden
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var filter = Filter.all
    @State private var orderDraft: CustomChannelOrderDraft?
    @State private var confirmsDiscard = false
    @State private var movingChannelID: String?
    @FocusState private var orderFocus: ChannelOrderFocus?
    #if os(tvOS)
    @State private var hasEnteredOrderRows = false
    #endif

    private var shouldRefreshOrder: Bool {
        scenePhase == .active && app.settingsSync.canWatchChannelOrder
    }

    var body: some View {
        ScrollViewReader { scroll in
            SettingsPage(title: String(localized: "Channels"), onExit: remoteExit) {
                channelBrowser(scroll)
            }
        }
        .task(id: shouldRefreshOrder) {
            guard shouldRefreshOrder else { return }
            await app.settingsSync.watchChannelOrder()
        }
        #if os(tvOS)
        .onChange(of: orderFocus) { previous, focus in
            // Focus may briefly disappear as a handle becomes the move buttons.
            guard orderDraft != nil, let focus else { return }
            if let movingChannelID, focus.moveControlsID != movingChannelID {
                self.movingChannelID = nil
            }
            switch focus {
            case .handle:
                hasEnteredOrderRows = true
            case .favorite, .visibility:
                if previous == .button { focusFirstOrderHandle() }
            default:
                break
            }
        }
        #endif
        #if os(iOS)
        .navigationBarBackButtonHidden(orderDraft != nil)
        .toolbar {
            if orderDraft != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancelOrder)
                }
            }
        }
        #endif
        .confirmationDialog("Discard order changes?", isPresented: $confirmsDiscard) {
            Button("Discard Changes", role: .destructive, action: closeOrder)
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private var remoteExit: (() -> Void)? {
        #if os(tvOS)
        {
            if let movingChannelID, orderFocus?.moveControlsID == movingChannelID {
                self.movingChannelID = nil
                orderFocus = .handle(movingChannelID)
            } else if orderDraft == nil {
                dismiss()
            } else {
                cancelOrder()
            }
        }
        #else
        nil
        #endif
    }

    private func channelBrowser(_ scroll: ScrollViewProxy) -> some View {
        let channels = matching
        let canEditOrder = app.customization.customChannels.count > 1 && !app.parentalControls.needsAuthorization
        return Group {
            channelSearch
            filters
            ForEach(ChannelSource.allCases, id: \.self) { source in
                let group = channels.filter { $0.definition.source == source }
                let draft = source == .custom ? orderDraft : nil
                if !group.isEmpty || draft != nil || (source == .custom && canEditOrder) {
                    SettingsSection(source.displayName) {
                        if source == .custom && (canEditOrder || draft != nil) {
                            if isEditingOrderOnTV && draft?.change(in: app.customization) == nil {
                                // Reserve the header space without creating a
                                // focus destination above an untouched draft.
                                orderButton(draft)
                                    .hidden()
                                    .accessibilityHidden(true)
                            } else {
                                orderButton(draft)
                            }
                        }
                    } content: {
                        if let draft {
                            orderRows(draft, scroll: scroll)
                        } else {
                            channelRows(group)
                        }
                    }
                }
            }
            if channels.isEmpty && orderDraft == nil {
                Text(query.isEmpty ? String(localized: "No channels here yet.") : String(localized: "No matching channels"))
                    .font(Typography.settingsBody)
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private func channelRows(_ channels: [Channel]) -> some View {
        let rows = ForEach(channels) { channel in
            ChannelListRow(definition: channel.definition, channel: channel, isReadOnly: isEditingOrderOnTV)
        }
        #if os(tvOS)
        // Keep row positions stable for remote focus across long lineups.
        return VStack(spacing: DesignTokens.Spacing.sm) { rows }
        #else
        return LazyVStack(spacing: DesignTokens.Spacing.sm) { rows }
        #endif
    }

    private var channelSearch: some View {
        Group {
            if isEditingOrderOnTV {
                Text(query.isEmpty ? String(localized: "Find a channel") : query)
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(DesignTokens.Opacity.muted)
            } else {
                TextField("Find a channel", text: $query)
            }
        }
        .font(Typography.settingsBody)
        .padding(.horizontal, DesignTokens.Spacing.md)
        .frame(minHeight: DesignTokens.Control.minimumHeight)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
    }

    private var isEditingOrderOnTV: Bool {
        #if os(tvOS)
        orderDraft != nil && hasEnteredOrderRows
        #else
        false
        #endif
    }

    private func orderButton(_ draft: CustomChannelOrderDraft?) -> some View {
        Button(draft == nil ? String(localized: "Edit Order") : String(localized: "Save Order")) {
            if let draft {
                if app.saveCustomChannelOrder(draft) { closeOrder() }
            } else {
                orderDraft = CustomChannelOrderDraft()
            }
        }
        .buttonStyle(RetroButtonStyle(
            prominence: draft == nil ? .secondary : .primary,
            scaleAnchor: .trailing,
            expandsOnFocus: !PlatformMetric.isTV
        ))
        .disabled(app.parentalControls.needsAuthorization)
        #if os(tvOS)
        .focused($orderFocus, equals: .button)
        .onMoveCommand(perform: moveFromOrderButton)
        .onKeyPress(.downArrow, phases: .down) { _ in
            guard orderFocus == .button else { return .ignored }
            return focusFirstOrderHandle() ? .handled : .ignored
        }
        #endif
    }

    #if os(tvOS)
    private var moveFromOrderButton: ((MoveCommandDirection) -> Void)? {
        guard orderDraft != nil else { return nil }
        return { direction in
            if direction == .down, orderFocus == .button { focusFirstOrderHandle() }
        }
    }
    #endif

    private func orderRows(_ draft: CustomChannelOrderDraft, scroll: ScrollViewProxy) -> some View {
        let definitions = draft.preview(in: app.customization)
        let hasOrderChange = draft.change(in: app.customization) != nil
        let resolved = Dictionary(app.lineup.filter { $0.definition.source == .custom }.map { ($0.id, $0) },
                                  uniquingKeysWith: { first, _ in first })
        return Group {
            #if os(tvOS)
            Text("Select a channel’s handle to move it.")
                .font(Typography.caption)
                .secondaryText()
                .frame(maxWidth: .infinity, alignment: .leading)
            #else
            Text("Drag the handles to reorder channels.")
                .secondaryText()
            #endif
            let rows = ForEach(Array(definitions.enumerated()), id: \.element.id) { index, definition in
                let focusSaveOrder: (() -> Void)? = index == 0 && hasOrderChange ? { orderFocus = .button } : nil
                let actions = ChannelMoveActions(
                    session: draft.session,
                    focus: $orderFocus,
                    movingChannelID: $movingChannelID,
                    up: index > 0 ? { moveOneSlot(definition.id, direction: .up) } : nil,
                    down: index + 1 < definitions.count ? { moveOneSlot(definition.id, direction: .down) } : nil,
                    focusSaveOrder: focusSaveOrder,
                    drop: { id in
                        guard orderDraft?.session == draft.session else { return false }
                        return move(from: id, to: definition.id)
                    }
                )
                ChannelListRow(definition: definition, channel: resolved[definition.id], reorder: actions)
                    #if os(tvOS)
                    .id(definition.id)
                    .onChange(of: index) {
                        // Moving the row keeps the same arrow focused, so tvOS
                        // doesn't scroll it back into view on its own.
                        guard case let .move(id, _) = orderFocus, id == definition.id else { return }
                        scroll.scrollTo(id)
                    }
                    #endif
            }
            #if os(tvOS)
            // Keep the handles available to the focus engine even when the
            // generated sections put My Channels far below the viewport.
            VStack(spacing: DesignTokens.Spacing.sm) { rows }
            #else
            LazyVStack(spacing: DesignTokens.Spacing.sm) { rows }
            #endif
        }
    }

    @discardableResult
    private func focusFirstOrderHandle() -> Bool {
        guard let orderDraft,
              let first = orderDraft.preview(in: app.customization).first
        else { return false }
        orderFocus = .handle(first.id)
        return true
    }

    private func cancelOrder() {
        guard let orderDraft else { return }
        if orderDraft.change(in: app.customization) == nil { closeOrder() }
        else { confirmsDiscard = true }
    }

    private func closeOrder() {
        #if os(tvOS)
        hasEnteredOrderRows = false
        orderFocus = .button
        #endif
        movingChannelID = nil
        orderDraft = nil
    }

    private func moveOneSlot(_ id: String, direction: ChannelMoveDirection) -> Bool {
        guard let orderDraft else { return false }
        let channels = orderDraft.preview(in: app.customization)
        guard let index = channels.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + direction.rawValue
        guard channels.indices.contains(target) else { return false }
        return move(from: id, to: channels[target].id)
    }

    @discardableResult
    private func move(from source: String, to target: String) -> Bool {
        guard var draft = orderDraft, draft.move(from: source, to: target, in: app.customization) else { return false }
        #if os(tvOS)
        orderDraft = draft
        #else
        withAnimation(DesignTokens.Motion.quickEase) { orderDraft = draft }
        #endif
        return true
    }

    @ViewBuilder
    private var filters: some View {
        if isEditingOrderOnTV {
            filterChips.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.horizontal, showsIndicators: false) { filterChips }
                .scrollClipDisabled()
        }
    }

    private var filterChips: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            chip(String(localized: "All \(app.lineup.count)"), .all)
            if app.pro.isPro {
                chip(String(localized: "Favorites \(app.lineup.filter(app.viewing.isFavorite).count)"), .favorites)
            }
            chip(String(localized: "Hidden \(app.lineup.filter(\.isHidden).count)"), .hidden)
        }
    }

    @ViewBuilder
    private func chip(_ title: String, _ value: Filter) -> some View {
        if isEditingOrderOnTV {
            Text(title)
                .font(Typography.bodyEmphasis)
                .padding(.horizontal, DesignTokens.Spacing.lg)
                .frame(minHeight: DesignTokens.Control.minimumHeight)
                .background(filter == value ? theme.surfaceRaised : theme.surface, in: Capsule())
                .opacity(DesignTokens.Opacity.muted)
        } else {
            Button(title) { filter = value }
                .buttonStyle(filter == value ? .retroPrimary : .retro)
        }
    }

    private var matching: [Channel] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return app.lineup.filter { channel in
            switch filter {
            case .all: break
            case .favorites: guard app.viewing.isFavorite(channel) else { return false }
            case .hidden: guard channel.isHidden else { return false }
            }
            return search.isEmpty || channel.name.localizedCaseInsensitiveContains(search)
                || channel.callSign.localizedCaseInsensitiveContains(search) || String(channel.number) == search
        }
    }
}

/// A channel's row: number, name and size open its page; the star and the eye
/// favorite and hide it in place.
private struct ChannelListRow: View {
    let definition: ChannelDefinition
    let channel: Channel?
    var reorder: ChannelMoveActions?
    var isReadOnly = false

    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var showsUpgrade = false

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            channelBox
            if isReadOnly {
                readOnlyIcon(isFavorite ? "star.fill" : "star")
                readOnlyIcon(isHidden ? "eye.slash" : "eye")
            } else {
                Button {
                    toggleFavorite()
                } label: {
                    Label(isFavorite ? String(localized: "Remove favorite") : String(localized: "Add favorite"),
                          systemImage: isFavorite ? "star.fill" : "star")
                        .labelStyle(.iconOnly)
                }
                .channelRowIconStyle()
                .modifier(ChannelOrderRowActionFocus(actions: reorder, target: .favorite(definition.id)))
                Button {
                    app.setHidden(!isHidden, channelID: definition.id)
                } label: {
                    Label(isHidden ? String(localized: "Show in guide") : String(localized: "Hide from guide"),
                          systemImage: isHidden ? "eye.slash" : "eye")
                        .labelStyle(.iconOnly)
                }
                .channelRowIconStyle()
                .modifier(ChannelOrderRowActionFocus(actions: reorder, target: .visibility(definition.id)))
            }
        }
        .opacity(isReadOnly ? DesignTokens.Opacity.muted : 1)
        .appSheet(isPresented: $showsUpgrade) { ProUpgradeSheet(entry: .favorites) }
    }

    private func readOnlyIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(Typography.bodyEmphasis)
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .frame(minHeight: DesignTokens.Control.minimumHeight)
            .background(theme.surface, in: Capsule())
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var channelBox: some View {
        if let reorder {
            HStack(spacing: DesignTokens.Spacing.sm) {
                label
                    .padding(.leading, DesignTokens.Spacing.md)
                    .padding(.vertical, DesignTokens.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ChannelOrderHandle(channelID: definition.id, name: definition.name, actions: reorder)
                    .padding(.trailing, DesignTokens.Spacing.xs)
            }
            .font(Typography.settingsBody)
            .frame(minHeight: DesignTokens.Control.minimumHeight)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
            .modifier(ChannelOrderDropTarget(actions: reorder))
        } else if isReadOnly {
            label
                .lineLimit(1)
                .font(Typography.settingsBody)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DesignTokens.Spacing.md)
                .padding(.vertical, DesignTokens.Spacing.sm)
                .frame(minHeight: DesignTokens.Control.minimumHeight)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
        } else {
            NavigationLink {
                ChannelDetailView(channelID: definition.id)
            } label: {
                label.lineLimit(1)
            }
        }
    }

    private var label: some View {
        ChannelRowLabel(definition: definition, channel: channel, isHidden: isHidden)
    }

    private var isHidden: Bool {
        if reorder != nil { return app.customization.hiddenChannelIDs.contains(definition.id) }
        return channel?.isHidden ?? false
    }

    private var isFavorite: Bool {
        channel.map(app.viewing.isFavorite) ?? app.viewing.favoriteIDs.contains(definition.id)
    }

    private func toggleFavorite() {
        guard app.pro.isPro else { showsUpgrade = true; return }
        if let channel { app.viewing.toggleFavorite(channel) }
        else if isFavorite { app.viewing.favoriteIDs.remove(definition.id) }
        else { app.viewing.favoriteIDs.insert(definition.id) }
    }
}

/// Channel number, name and size for list rows.
private struct ChannelRowLabel: View {
    let definition: ChannelDefinition
    let channel: Channel?
    let isHidden: Bool

    @Environment(\.rowIsFocused) private var rowIsFocused

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            Text(String(definition.number))
                .font(Typography.channelNumber)
                .frame(width: DesignTokens.Spacing.xxl, alignment: .trailing)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                Text(definition.name)
                    .lineLimit(1)
                Text(detail)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: DesignTokens.Spacing.sm)
        }
        .opacity(isHidden && !rowIsFocused ? DesignTokens.Opacity.muted : 1)
    }

    private var detail: String {
        let size = channel.map { String(localized: "\($0.items.count) programs · \(ScheduleFormatting.hours($0.totalRuntime))") }
            ?? String(localized: "Unavailable on this device")
        return isHidden ? String(localized: "Hidden from guide") + " · " + size : size
    }
}

private enum ChannelOrderFocus: Hashable {
    case button
    case handle(String)
    case favorite(String)
    case visibility(String)
    case move(String, ChannelMoveDirection)
    case done(String)

    var moveControlsID: String? {
        switch self {
        case let .move(id, _), let .done(id): id
        default: nil
        }
    }
}

private struct ChannelOrderRowActionFocus: ViewModifier {
    let actions: ChannelMoveActions?
    let target: ChannelOrderFocus

    func body(content: Content) -> some View {
        #if os(tvOS)
        if let actions {
            content.focused(actions.focus, equals: target)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private enum ChannelMoveDirection: Int, Hashable {
    case up = -1
    case down = 1
}

private struct ChannelMoveActions {
    let session: UUID
    let focus: FocusState<ChannelOrderFocus?>.Binding
    let movingChannelID: Binding<String?>
    let up: (() -> Bool)?
    let down: (() -> Bool)?
    let focusSaveOrder: (() -> Void)?
    let drop: (String) -> Bool
}

private struct ChannelOrderHandle: View {
    let channelID: String
    let name: String
    let actions: ChannelMoveActions

    @Environment(\.theme) private var theme
    #if os(tvOS)
    private var isFocused: Bool { actions.focus.wrappedValue == .handle(channelID) }
    private var showsMoveButtons: Bool { actions.movingChannelID.wrappedValue == channelID }
    #endif

    var body: some View {
        #if os(tvOS)
        if showsMoveButtons {
            moveButtons
        } else {
            accessibleHandle
        }
        #else
        accessibleHandle
        #endif
    }

    private var accessibleHandle: some View {
        handle
            .accessibilityLabel(Text("Reorder \(name)"))
            .accessibilityActions {
                if let up = actions.up { Button("Move Up") { _ = up() } }
                if let down = actions.down { Button("Move Down") { _ = down() } }
            }
    }

    private var handle: some View {
        #if os(tvOS)
        Button {
            actions.movingChannelID.wrappedValue = channelID
            actions.focus.wrappedValue = .move(channelID, actions.up == nil ? .down : .up)
        } label: {
            dots
                .foregroundStyle(isFocused ? theme.textOnFocus : theme.accent)
        }
        .channelRowIconStyle()
        .focused(actions.focus, equals: .handle(channelID))
        .onMoveCommand(perform: moveToSaveOrder)
        .onKeyPress(.upArrow, phases: .down) { _ in
            guard isFocused, let focusSaveOrder = actions.focusSaveOrder else { return .ignored }
            focusSaveOrder()
            return .handled
        }
        #else
        dots
            .foregroundStyle(theme.accent)
            .frame(width: RetroIconButtonStyle.diameter, height: RetroIconButtonStyle.diameter)
            .background(theme.surfaceRaised, in: Circle())
            .contentShape(Circle())
            .draggable(ChannelOrderDrag(session: actions.session, channelID: channelID))
            .accessibilityElement(children: .ignore)
        #endif
    }

    private var dots: some View {
        VStack(spacing: DesignTokens.Spacing.xs) {
            ForEach(0..<3) { _ in
                HStack(spacing: DesignTokens.Spacing.xs) {
                    Circle().frame(width: DesignTokens.Spacing.xxs, height: DesignTokens.Spacing.xxs)
                    Circle().frame(width: DesignTokens.Spacing.xxs, height: DesignTokens.Spacing.xxs)
                }
            }
        }
    }

    #if os(tvOS)
    private var moveToSaveOrder: ((MoveCommandDirection) -> Void)? {
        guard let focusSaveOrder = actions.focusSaveOrder else { return nil }
        return { direction in
            if direction == .up, isFocused { focusSaveOrder() }
        }
    }

    private var moveButtons: some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            moveButton("Move Up", systemImage: "arrow.up", direction: .up, action: actions.up)
            moveButton("Move Down", systemImage: "arrow.down", direction: .down, action: actions.down)
            Button("Done") {
                actions.movingChannelID.wrappedValue = nil
                actions.focus.wrappedValue = .handle(channelID)
            }
            .focused(actions.focus, equals: .done(channelID))
        }
        .buttonStyle(.retro)
    }

    private func moveButton(_ title: LocalizedStringKey, systemImage: String, direction: ChannelMoveDirection,
                            action: (() -> Bool)?) -> some View {
        let focus = ChannelOrderFocus.move(channelID, direction)
        return Button {
            guard action?() == true else { return }
            actions.focus.wrappedValue = focus
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
        }
        .focused(actions.focus, equals: focus)
        // Keep the current control focused at either end, so another Select
        // cannot accidentally move the channel back or finish the edit.
        .opacity(action == nil ? DesignTokens.Opacity.muted : 1)
    }
    #endif
}

#if os(iOS)
private struct ChannelOrderDrag: Codable, Transferable {
    let session: UUID
    let channelID: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
            .visibility(.ownProcess)
    }
}
#endif

private struct ChannelOrderDropTarget: ViewModifier {
    let actions: ChannelMoveActions
    #if os(iOS)
    @Environment(\.theme) private var theme
    @State private var isTargeted = false
    #endif

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.medium)
                        .strokeBorder(theme.accent, lineWidth: DesignTokens.Stroke.focus)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: ChannelOrderDrag.self) { items, _ in
                guard let item = items.first, item.session == actions.session else { return false }
                return actions.drop(item.channelID)
            } isTargeted: { isTargeted = $0 }
        #else
        content
        #endif
    }
}

private extension View {
    /// Round icons on iPhone and iPad; focusable capsules on Apple TV.
    @ViewBuilder
    func channelRowIconStyle() -> some View {
        #if os(tvOS)
        buttonStyle(.retro)
        #else
        buttonStyle(.retroIcon)
        #endif
    }
}
