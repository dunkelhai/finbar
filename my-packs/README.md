# my-packs

Your personal packs go here. Everything in this folder except this README is
ignored by git, so you can drop in any GIF you like without publishing it.

```
my-packs/
  my-pack/
    pack.json
    idle.gif
    working.gif
    happy.gif
    ...
```

Then run:

```bash
make install-packs                         # copies them to ~/Library/Application Support/Finbar/packs
build/Finbar.app/Contents/MacOS/finbar pack use my-pack
```

Start a new pack from a template with `finbar pack new my-pack`, or see the
"Creating a pack" section of the main README.
