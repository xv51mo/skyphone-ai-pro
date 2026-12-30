# SkyPhone Pro External (experimental)

This separate variant has no embedded GlideTunnel provider and requests no
Network Extension entitlement on the host. It cannot create its own VPN.
The original Pro branch and upstream TestFlight application are unchanged.
It can use an already running, user-authorized local reflector such as a
compatible LocalDevVPN installation, with Device IP 10.7.0.1/32 and Tunnel IP
10.7.1.1/32. It verifies the selected interface and nonce round trip; native
pairing, device identity verification and Developer Mode remain mandatory.
A normal remote VPN is not suitable. The VPN remains owned by its own app.
Use the signing service for the separate bundle identifier
com.skyphonepro.practice.external (and its activity extension). Store
certificate compatibility and actual iPhone operation are unverified.
No signing secrets are required for an unsigned build. Build with Xcode 27.
