module OpponentCapture
  # Same watcher as the schedule capture, pointed at the opponent picker's team card: move through the logo grid with
  # the controller and pause on each team; every new card that holds still is saved. Only the card is watched (the grid's
  # cursor highlight is ignored), and a card only counts as a repeat if its text is almost identical, since two teams'
  # cards share all their labels. Read afterwards by OpponentCaptureJob.
  class Session < ScheduleCapture::Session
    def label = "opponents"
    def signature_box = "0.55,0.10,0.98,0.85"
    def paths_kind = nil
    def dup_threshold = "0.97"
    def every_seconds = "0"
  end
end
