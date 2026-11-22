FAMILY MINIDV ARCHIVE  -  DISC @NN@ OF @NDISCS@   (volume label @LABEL@)
Written @DATE@

WHAT IS THIS
  Raw DV captures of the family MiniDV tapes, one folder per tape, under /tapes/.
  The full archive is @NDISCS@ discs. INDEX.txt / INDEX.csv list every tape and
  which disc it is on (identical on every disc).

FILES
  README.txt          this file
  INDEX.txt/.csv      every tape -> disc number, size, file count
  THISDISC.sha256     SHA-256 of every file on this disc
  MANIFEST-ALL.sha256 SHA-256 of every file on every disc ("discNN/tapes/...")
  notes.txt           capture notes
  tapes/              the tape folders
  tools/              dvdisaster source code + manual (needed for repair)

  .dv files are raw DV streams; VLC, ffmpeg/ffplay and most editors play them.

CHECK THIS DISC (Linux/macOS, from the disc's root folder)
  sha256sum -c THISDISC.sha256          (macOS: shasum -a 256 -c THISDISC.sha256)

ERROR CORRECTION
  The disc image was augmented with dvdisaster RS03 error-correction data
  (~25% redundancy) stored in the sectors after the filesystem. It protects the
  WHOLE disc, including the filesystem itself. Burned without defect management,
  so dvdisaster ALWAYS needs --no-bdr-defect-management for this disc.

  Built with: @DVDISASTER@
  (https://github.com/speed47/dvdisaster - source copy in tools/)

IF THE DISC HAS READ ERRORS
  1. Read the disc to an image, tolerating bad sectors (repeat a few times or in
     another drive if errors remain; dvdisaster fills in what it can each pass):
       dvdisaster -d /dev/sr0 --no-bdr-defect-management --adaptive-read -r -i rescued.udf
  2. Repair from the embedded error-correction data:
       dvdisaster -i rescued.udf --no-bdr-defect-management -f
  3. Mount and check:
       sudo mount -t udf -o loop,ro rescued.udf /mnt/x
       cd /mnt/x && sha256sum -c THISDISC.sha256
  If dvdisaster can't talk to the drive (some USB drives hang), read the disc
  with GNU ddrescue instead, then repair the image the same way (step 2):
       ddrescue -b 2048 -r3 /dev/sr0 rescued.udf rescued.map
       dvdisaster -i rescued.udf --no-bdr-defect-management -f
  Before giving up on a disc, try another drive. dvdisaster -t shows how many
  sectors are recoverable.

TAPES ON THIS DISC
