# SkyPhone AI Pro — development preview

This is an unofficial fork of anandx/skydive-ios at `42217f274467e1bb375b81fd816a3a921d20c469` (upstream 0.30.0 build 116). The original app remains separate: a distinct default bundle ID `com.skyphonepro.practice` and reply URL scheme `skyphonepro` are used. Update the bundle ID in `Config/Local.xcconfig` to one unique to your Apple developer team. No credentials are included.

## Added features
- Settings → Pro tools → Chess practice, disabled while a live voice session is running. Stockfish.js 19.0.2 Lite single-threaded with NNUE and chess.js 1.4.0 run locally in a WebKit view, using UCI and legal move validation. Choose bot play with either color or analysis, with three candidate variations and time budgets; view FEN and PGN. No interaction with external rated games.
- Import an image with printed FEN using Apple Vision OCR. Candidate text requires explicit review; the manual board editor is an alternative for screenshots containing only pieces. Automatic piece classifier is not yet implemented; missing game state must be entered, not guessed.
- Additional local supervised `Verify Tap <label>` command checks a unique label on two separate frames before sending one tap. The next frame is inspected and the outcome remains user-confirmed. Does not claim a successful input reached the intended UI, and never retries automatically. Existing `Tap`, `Type`, scrolling and voice sessions retain their original paths.
- Engine data is generated from pinned packages (`Scripts/prepare-chess-pro.py`, exact archive digests). See `THIRD_PARTY_NOTICES.md` and embedded licenses for corresponding source.

## Build
1. On macOS select Xcode 27; install Git, Python 3, Node.js/npm, XcodeGen, ripgrep and Rust via rustup. Run `bash Scripts/build-macos.sh` from the checkout. It downloads the pinned engine and upstream native dependencies, runs the UCI smoke test, creates an unsigned device IPA at `.build/cell-use-demo-unsigned.ipa` and runs the upstream Swift and supervised-agent tests.
2. Alternatively manually run **Validate cell-use** in GitHub Actions. The original workflow uses `xcode-27` and uploads the unsigned IPA under `unsigned-cell-use-demo`; enable workflows on the fork if needed. Runner availability and billing depend on the account.
3. For a device-installable IPA, set your own team and bundle ID in `Config/Local.xcconfig`, regenerate with `xcodegen generate`, open `CellUseDemo.xcodeproj` on the Mac, enable automatic signing for the host and embedded extensions, and use Product → Archive → Distribute App → Debugging or Release Testing for a registered iPhone. Preserve Network Extensions (packet-tunnel-provider) entitlements. Do not put certificates, provisioning profiles, pairing records or tokens in GitHub.
4. Install the signed build, enable Developer Mode and pair/prepare the iPhone following the original setup. Service access remains subject to the existing SkyPhone/ChatGPT account requirements. The original app’s credentials are not copied to this fork.

## Validation
`node Tests/ChessPractice/engine-test.cjs` checks the actual bundled Stockfish WASM via Node UCI and legal chess moves. `Tests/ChessPractice/browser-test.cjs` exercises the board and engine in Chromium (requires Playwright and a browser). Do not treat a passing host test as proof of iOS UI compatibility, entitlement/signing or original feature parity. Test on a physical iPhone: pairing, VPN, voice session, pause/resume, input, app launch, notifications, both practice colors, FEN import, background cancellation and verified tap.
