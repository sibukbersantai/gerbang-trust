# Roadmap

Done means tested in CI. Ideas and help are welcome in issues.

## Now
- [x] Shared core: posture, policy engine, kill switch, setup codes, number matching, audit chain, wire protocol
- [x] Self-hosted server with setup codes, signed approvals, push-bombing guard, lock, sign-out, revoke, policy updates, renewal
- [x] iOS app that works with a real server, and a demo mode that works offline
- [x] Docker image, Compose file with automatic HTTPS, admin script
- [x] English and Japanese

## Next
- [ ] APNs wake-up so a locked phone learns at once, even when the app isn't open
- [ ] App Attest: the server checks that answers come from the real app on a real device
- [ ] Web admin page: devices, people, policy editor, audit log
- [ ] OpenID Shared Signals (CAEP/RISC) receiver, so a lock in Okta, Entra ID or Google Workspace reaches phones
- [ ] Sign-in plugins: Keycloak authenticator, PAM module for SSH, RADIUS for VPNs
- [ ] Passkey sign-in for work sites inside the secure browser

## Later
- [ ] Postgres storage and more than one server instance
- [ ] Android app using the same protocol
- [ ] Third-party security audit
