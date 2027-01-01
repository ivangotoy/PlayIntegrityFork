## Custom Fork v19

- Improve autopif4 to fallback to a random device when no matching Pixel Canary build is found
- Add optional skipping of device matching from Action button if skipmatchdevice file exists
- Fix autopif4 Platform Beta check and commented security_patch on TEESim v4.x/OMK
- Update autopif4/migrate for new enforced prop check on all and RKP keybox requirement for some Pixel Canary prints

### Fork build (Forgejo)

- Fix autopif4 to stop and keep the existing custom.pif.prop when migrate.sh fails to convert the new print
- Fix trailing spaces/tabs of custom.pif.prop values being read as part of the value by the Zygisk module
- Fix a custom.pif.prop holding only comments to unload the Zygisk module like a missing config
- Fix WebUI JSON import writing values the Zygisk module would split into extra entries or cut short
- Fix migrate.sh writing an invalid custom.pif.json for a value holding an escaped backslash
- Fix autopif4 hanging on a Factory Image server that never answers the release date check (now stops after 10 seconds)
- Fix migrate.sh to exit with an error and put the previous file back when writing the converted file fails
- Fix autopif4 to keep the existing custom.pif.prop when writing or installing the new print fails
- Include upstream Action change to detect running in Magisk yet another way
- Fix autopif4, migrate.sh and the WebUI to keep the existing config when a full disk cuts a write short and the tool still reports success
- Fix WebUI settings switches to leave custom.pif.prop as it was when the change cannot be written
- Fix autopif4 to leave Tricky Store's security_patch.txt as it was when updating it fails
- Fix the module update to stop when restoring the existing config files fails instead of installing cut-off copies
- Fix a cut-off copy of a ROM overlay config to be removed and copied again on the next boot
- Include upstream Action change to support KsuWebUI-SN and open WebUI X in its existing process
- Fix autopif4 to not date a new print with the release date saved by an earlier run when the Factory Image cannot be probed
- Fix the copied ROM overlay config to be rebuilt from the ROM's current config on every boot, so a ROM update no longer leaves an outdated copy in place
- Fix the overlay config rebuild to keep the previous copy when copying the ROM's config fails for one hidden overlay, instead of rebuilding it for another overlay in the same config with the first one's entry left active
- Fix the install message about a commented-out overlay config entry to be shown only when the copied config really comments that entry out
- Fix that install message to be shown only for the overlay config copy the module keeps, also when another hidden overlay in the same config stops the new copy from being used
- Fix autopif4 adding an empty line to the end of Tricky Store's security_patch.txt on every run when busybox sed runs it
- Include upstream change to run uninstall.sh only once and then remove it when skippersistprop is used
- Include upstream autopif4 change to clear all its scratch files from the previous run
- Include upstream Action change to drop KsuWebUI-SN support, which is no longer maintained
- Fix autopif4 to stop when it cannot enter its work directory, instead of deleting and writing files relative to the directory it was started from

#### Fork build after v19(190001)-CI-ci19

- Include upstream Action change to generate a print when run from STingerLab-SN instead of opening another WebUI app, without the closing delay on APatch
- Include upstream WebUI change to follow the system (Monet) colors, with a theme button that cycles Auto, Light and Dark
- Include upstream WebUI changes to keep the page, the fullscreen output and the editor clear of system bars and display cutouts
- Include upstream WebUI fix for the Output header moving down when expanded
- Include upstream WebUI change to open the Output box when root access through the app hosting the WebUI is missing
- Fix the WebUI page to return to where it was scrolled to when the fullscreen output is closed
- Name .json files in the WebUI import hints, and every refused character in its import error
- Fix a list or an object as a value in the config to be skipped by the Zygisk module, as a deeply nested one ended the DroidGuard process on every start
- Fix autopif4 to treat what it downloads as text only: no file patterns in the device list, no Factory Image address that is not a web address, and no page larger than 64 MiB

## Custom Fork v18

- Support further upstream prop area compacting implementation
- Fix autopif4 to check latest Pixel Beta device list
- Fix autopif4 to timeout downloads in case of hung connections
- Update Action for ReSukiSU support and root shell edge cases
- Improve autopif4 to extend TEESim v3.x advanced security_patch.txt setup support to TS-OSS v3.x
- Improve autopif4 to warn TEESim v4.x and OMK need manual config updates
- Fix <A13 PI, Wallet and RCS failures from new GMS detection of Dobby hook

_[Full changelogs](https://github.com/osm0sis/PlayIntegrityFork/releases)_
