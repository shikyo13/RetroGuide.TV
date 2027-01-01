import RetroGuideKit
import SwiftUI

/// The steps of connecting a server (choose Plex or Jellyfin, sign in, choose
/// server, choose libraries), shared by first-run onboarding and "Add a server" in Settings.
struct ServerSetupStepsView: View {
    let model: OnboardingModel
    let onCancel: () -> Void
    /// Opens the demo, where it's offered: first setup, without a server yet.
    var onDemo: ((DemoSession.Origin) -> Void)?
    var libraryConfirmTitle = String(localized: "Build My Channels")
    let onComplete: (OnboardingModel.PendingServer, Set<String>) -> Void

    private var sharedLibraryAction: ((ServerKind) -> Void)? {
        guard model.excludedServerIDs.isEmpty else { return nil }
        return { kind in model.connectSharedLibrary(kind) }
    }

    private func demoAction(from origin: DemoSession.Origin) -> (() -> Void)? {
        guard let onDemo, model.excludedServerIDs.isEmpty else { return nil }
        return { onDemo(origin) }
    }

    var body: some View {
        Group {
            switch model.step {
            case .welcome:
                WelcomeStepView(
                    onPlex: model.beginPlex,
                    onJellyfin: model.beginJellyfin,
                    onDemo: { onDemo?(.setup) },
                    onSharedLibrary: model.connectSharedLibrary
                )
            case .choosingKind:
                ServerKindStepView(onPlex: model.beginPlex, onJellyfin: model.beginJellyfin, onCancel: onCancel)
            case let .linking(code):
                PlexLinkStepView(
                    code: code,
                    signIn: model.plexSignIn,
                    isPlexUnreachable: model.isPlexUnreachable,
                    switchingAccounts: model.switchingPlexAccounts,
                    onSwitchSignIn: model.switchPlexSignIn,
                    onSignInOpened: model.plexSignInOpened,
                    onSignInClosed: model.plexSignInClosed,
                    onCancel: onCancel
                )
            case let .choosingServer(servers, accountHasServers):
                ServerPickerStepView(
                    servers: servers,
                    accountHasServers: accountHasServers,
                    onDemo: demoAction(from: model.plexIssues.contains(.accountEmpty) ? .emptyAccount : .setup),
                    onSharedLibrary: sharedLibraryAction,
                    onChoose: model.choose,
                    onSearchAgain: {
                        model.record(UsageEvent.SetupStep.plexSearchAgain)
                        model.beginPlex()
                    },
                    onReturn: model.beginPlex,
                    onAnotherAccount: model.useAnotherPlexAccount,
                    onJellyfin: model.beginJellyfin,
                    onCancel: onCancel,
                    displayName: model.plexDisplayName,
                    issues: model.plexIssues
                )
            case let .findingJellyfin(scan, isSearching):
                JellyfinFindStepView(
                    scan: scan,
                    existingServer: model.existingJellyfinServer,
                    onDemo: demoAction(from: .setup),
                    onSharedLibrary: sharedLibraryAction,
                    isSearching: isSearching,
                    onChoose: model.chooseJellyfin,
                    onChooseNotSecure: model.offerPlainHTTP,
                    onSearchAgain: {
                        model.record(UsageEvent.SetupStep.jellyfinSearchAgain)
                        model.findJellyfinServers()
                    },
                    onEnterAddress: model.enterJellyfinAddress,
                    onCancel: onCancel
                )
            case let .waitingForLocalNetwork(kind):
                LocalNetworkStepView(
                    kind: kind,
                    onEnterAddress: model.enterJellyfinAddress,
                    onConnectOverInternet: model.connectPlexOverInternet,
                    onCancel: onCancel
                )
            case let .offeringPlainHTTP(address):
                JellyfinPlainHTTPStepView(
                    address: address,
                    onConnect: { model.connectWithoutEncryption(address) },
                    onBack: model.backFromPlainHTTPOffer
                )
            case let .enteringJellyfinAddress(message):
                JellyfinAddressStepView(
                    address: model.lastJellyfinAddress,
                    message: message,
                    onConnect: model.connectToJellyfin,
                    onBack: model.backFromJellyfinAddress,
                    onSearch: { address in
                        model.lastJellyfinAddress = address
                        model.findJellyfinServers()
                    }
                )
            case let .jellyfinSignIn(signIn):
                JellyfinSignInStepView(
                    signIn: signIn,
                    onSignIn: model.signInToJellyfin,
                    onUsePassword: model.useJellyfinPassword,
                    onUseQuickConnect: model.useJellyfinQuickConnect,
                    onCancel: onCancel
                )
            case let .connecting(name):
                ConnectingStepView(serverName: name, onCancel: cancelConnecting)
            case let .choosingLibraries(pending):
                LibraryPickerView(libraries: pending.libraries, confirmTitle: libraryConfirmTitle) { selected in
                    onComplete(pending, selected)
                }
            case let .failed(message):
                FailureStepView(message: message, onRetry: model.retry, onCancel: onCancel)
            }
        }
        #if os(tvOS)
        .remoteExitCommand(perform: remoteBack)
        #endif
        .transition(.opacity)
        .animation(DesignTokens.Motion.standardEase, value: model.step)
    }

    private func cancelConnecting() {
        if !model.cancelConnecting() { onCancel() }
    }

    #if os(tvOS)
    /// Let the system handle Back only at the start of setup.
    private var remoteBack: (() -> Void)? {
        switch model.step {
        case .welcome: nil
        case .enteringJellyfinAddress: model.backFromJellyfinAddress
        case .findingJellyfin, .waitingForLocalNetwork(.jellyfin): model.leaveJellyfin
        case .offeringPlainHTTP: model.backFromPlainHTTPOffer
        case .connecting: cancelConnecting
        default: onCancel
        }
    }
    #endif
}
