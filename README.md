# IPA Signer (iOS)

SwiftUI app that signs IPAs on the phone, using zsign compiled in.

## Build (no Mac needed)
1. Create a GitHub repo and push the contents of this folder as its root.
2. The "Build IPA" workflow runs on push (or use Actions > Run workflow).
3. Download the `IPASigner-unsigned` artifact, which contains `IPASigner-unsigned.ipa`.
4. Sign that IPA once with the PC signer and install it on your phone.

## Use
Pick an IPA, a .p12 and a .mobileprovision, enter the password, tap Sign.
Share the result to your sideloader, or find it in Files > IPA Signer > Signed.
The certificate and profile are remembered on the device; the password is kept in the Keychain.
