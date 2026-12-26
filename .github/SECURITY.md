# Security

This is a hobby project without guaranteed support. Only the newest state of the main branch gets fixes.

**Reporting:** please use "Report a vulnerability" in the Security tab of this repository and do not open a public issue. If the tab is missing, open an issue that only asks for a private contact, without details.

If the problem is also in the original game, please report it to [UltraStar Deluxe](https://github.com/UltraStar-Deluxe/USDX) as well.

**Good to know**
- Song files and playlists from others are read by the game and by libraries such as FFmpeg. Only use files you trust.
- The game has no login data for song websites and handles no cookies.
- With "Phone as remote" turned on, the game answers phones in the home network over plain HTTP. Anyone with the guest code can search the library and wish songs; only the host code steers the game. The page reads only song details and covers, no scores, files or player data. Codes end when the game closes, C makes new ones. Turn it off on networks you do not trust.
- The optional relay (`relay/`) passes the phones' questions to the game, which checks the keys as in the home network. Keep its token secret: whoever has it can open rooms on your relay, though not reach your game. The QR code holds only a room number and a key that end with the evening.
