# Phones as remote

Off by default, turned on in the settings ("Phone as remote"). The TV shows a QR code. Guests scan it and wish for songs, more wishes for one song move it up. The host gets a second code and can also steer the game: choose who sings, start, pause, skip. The phones need no app, only a browser. Without a relay they have to be in the same Wi-Fi as the game, the game answers on a port from 8127 on. Every request needs the random key from the code, and there are limits per address.

<img src="screenshots/phone.jpg" alt="The guest page on a phone: search, songs with a Wish button, wishes and queue" width="300">

The game never needs a phone: everything works with keyboard and controller as before.

A relay lets phones join from any network, mobile data included. It is optional and self-hosted: a small Cloudflare Worker in `relay/`, set up and explained in [relay/README.md](../relay/README.md). The game connects out to it, nothing in the home network has to be opened. Its address and password go into `config.ini`, see [settings.md](settings.md). There is no relay run by this project. With a relay the TV also shows a short code next to the guests' QR code, for guests without a camera or too far from the TV: they open the relay's address and type it. Over the home network alone there is no code, only the QR code.
