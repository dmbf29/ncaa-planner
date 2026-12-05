module OpponentCapture
  # Same watcher as the schedule capture, pointed at the opponent picker's team card: move through the logo grid with
  # the controller and pause on each team; every new card that holds still is saved. Only the card's mascot / name / city
  # block is watched: the rest of the screen (the whole card included) kept "moving" on a real capture and nothing ever
  # settled, while the name only changes with the team. A card only counts as a repeat if its text is almost identical,
  # since two teams' cards share all their labels. --debug logs the change per tick to watcher.log for tuning.
  # Read afterwards by OpponentCaptureJob.
  class Session < ScheduleCapture::Session
    def label = "opponents"
    def signature_box = "0.45,0.22,0.93,0.36"
    def paths_kind = nil
    def dup_threshold = "0.97"
    def every_seconds = "0"
    # A screenshot takes ~0.8s, and on a real capture the teams were paged through at about one per screenshot, so a card
    # is saved on the first look that matches the one before (no extra settle time) and looks are taken back to back.
    # --no-ocr: each card is saved as soon as it's queued. With the usual OCR pass a capture fell ~16 cards behind and
    # lost them at Stop; repeats are still caught by picture, and the cards are read properly afterwards anyway.
    def extra_args = [ "--debug", "--settle", "0", "--interval", "0.05", "--no-ocr" ]
  end
end
