# Guess the Character

"Guess the Character" -- the Hedbanz-style game from The Best in Jest: every player is secretly
assigned a character they **can't see themselves**, and they take turns asking yes/no questions
until they work out who they are. Two to eight people play. Fewest turns wins.

One website, two ways to play it, both dealing from one shared library of characters:

- **On phones** (*Who Am I?* → *Phones on Foreheads*, from the website's home page). Heads Up–style: each player
  holds a phone to their forehead, showing their character to the room, and tilts to answer.
  → [src/web/README.md](src/web/README.md) · design: [docs/mobile-app-plan.md](docs/mobile-app-plan.md)
- **On computers** (*Who Am I?* → *Everyone at a Screen*, `/desk/`). Every screen shows everyone's character but
  its owner's -- whoever is asking questions big in the middle, everyone else in a strip along the
  bottom; on your turn you **type** who you think you are. A clear match counts, a clear miss is just a miss, and
  anything close goes to the other players to rule on. Each player keeps notes, shown live to
  everyone -- a note that would name someone's character is refused.
  → [src/web/README.md](src/web/README.md)

And a second game on the same web server: **Draw the Character** (*Doodle Dash* on the site, `/draw/`), on phones and
computers alike in one room. One player draws a character they picked from three; everyone else
types guesses. The hints wait for the drawing: the kind of work at a quarter of the time, the
blanks at half, letters written in from there, the work itself for the last quarter. Faster
guesses score more, the drawer scores for everyone who gets it, and the night's drawings come
back at the end with accolades and a vote for the best, each one saveable. Or play it as
**Telephone**: everyone at once, each chain passed along -- draw, guess, draw -- then replayed card
by card to see where it went wrong.

The website's home page asks which game: *Who Am I?* (then phones or computers) or *Doodle Dash*. In every game a **Room** button lists
who is in the room and lets anyone leave, and the host remove anyone or pause the game. Every
page has a **Dark Mode** switch (remembered per browser; until it's pressed, the device's own
setting decides).

## Quick start

```bash
npm install
cp .env.example .env      # optional: TMDB_API_KEY, for one of the image fillers
```

Phones need HTTPS for their motion sensors, hence `web:secure`:

```bash
npm run web:secure        # HTTP on :4180 and HTTPS on :4443
```

Or behind a Cloudflare tunnel, for playing off the LAN:

```bash
npm run start:all -- --secure --tunnel
```

On the machine that hosts the site, `scripts\install-autostart.ps1` registers two scheduled tasks:
the launcher above, which runs whether or not anyone is signed in (so the site comes back within five
minutes of a reboot, and of the launcher exiting), and the host keeper (`scripts/host-keeper.js`),
which every two minutes deploys whatever has merged to main -- restarting only once no game is in
progress -- and restarts a site that stops answering. Their logs are `data/host-keeper/keeper.log`
and `data/host-keeper/launcher.log`. To take a machine off hosting, disable the launcher task.

A fresh database has no characters. Seed the library and choose what the web plays with -- see [The compendium › Seeding](docs/compendium.md#seeding-character-lists) and
[Choosing which lists you play with](docs/compendium.md#choosing-which-lists-you-play-with).

## The docs

| | |
| --- | --- |
| [docs/compendium.md](docs/compendium.md) | The character library: difficulty, images, rerolls, scopes, the typed-guess checker, seeding, browsing |
| [src/web/README.md](src/web/README.md) | The web games: phones, computers and Draw -- running, testing, how each plays |
| [docs/architecture.md](docs/architecture.md) | How the repo is laid out, where state lives, restarts, tests |
| [CLAUDE.md](CLAUDE.md) | Working notes: the rules that keep the code honest, and the bugs that taught them |
| [docs/multiplayer-design.md](docs/multiplayer-design.md), [docs/multiplayer-ux.md](docs/multiplayer-ux.md), [docs/mobile-app-plan.md](docs/mobile-app-plan.md) | Design records: why the rules and the web app are the way they are |

## Developing

```bash
npm test                  # the unit suite -- no network
npm run check:web-socket  # boots the real web server and plays full games over sockets
```

Both must pass before a commit. More in [Architecture › Development](docs/architecture.md#development).
