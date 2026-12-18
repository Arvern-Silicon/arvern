# Open PDKs

The flow looks for the PDKs in `open_pdks` here: a link to a PDK root as
`ciel` (`pip install ciel`) installs it (the `sky130A`,
`gf180mcuD` and `ihp-sg13g2` folders side by side). The link is local and not
tracked; create it once:

```bash
ciel enable --pdk-root /path/to/open_pdks --pdk-family sky130 <version>   # and gf180mcu, ihp-sg13g2
ln -s /path/to/open_pdks open_pdks
```

`$PDK_ROOT` or the script's `-pdk_root` option take precedence over the link;
without either, the flow falls back to `~/.ciel`, ciel's default location.
The versions LibreLane expects are listed in its `pdk_hashes.yaml`.
