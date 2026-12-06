# process mp3 files
- main script: `process_mp3_files.ps1`
A driver will call this main script.
The main scripts calls worker scripts.
Goal is to trim and equalize the mp3 file so it has only clear even speech, with the louder sections removed,  making it ideal to listen to while going to sleep.

## process silence
- script: `process_silence4.ps1`
- silence: ffmpeg filter silencedetect used to mark the silence for block analysis, but we do not delete silence. Aim is to detect the loud sections only. Then categorise the blocks for analysis.
- SLR:  silence loudness ratio is length of very loud sections divided by length of normal sections. 
Use RMS histogram if SLR less than 0.0005 or if grater than 0.05. Outside this range the silence detect result may be invalid so compare the RMS level histogram with silence log to make a good decision on what the very loud sections are to be deleted.


## process siltrim 
- script: `process_siltrim.ps1`
siltrim will trim the very loud sections from the mp3 and equalize out the high pitch and then normalize the overall levels. siltrim handles the start and end of the file separately to the mid sections. Silence marks are detected then interpolate will divide the sections into small blocks for section smoothing. The very loud blocks indicate the delete sections. The normal loud blocks indicate speech sections that we keep. 
- start: Trim will typically remove the start of a mp3 file for 30 seconds (up to 90 seconds) because it will be louder than the following normal section of 5 to 15 minutes. Detect the loud section at the start and remove it in one contiguous section.
- mid: The middle  of the file may have very loud sections of 30 to 90 seconds, followed by normal loud sections of 10 to 15 minutes, but this needs to be detected and a smart algorithm used to decide what to delete and what to retain.
- end: The last 30 seconds of a file is typically louder and if so should be removed in one simple block.
- interpolate: Dont remove blocks if less than 5 seconds, try to interpolate other nearby block within 10 seconds and make it once contiguous block to delete. If deleting a block then expect 10 minute of normal volume level, but test this and make a smart decision.
- music: a section may be an loud music track that is typically loud and approx 1-3 minutes length. Loud music will disturb my sleep so the section will be deleted. Music blocks have few silence marks.
- commercial: a section may be an advertising commercial that is typically loud and approx 1 minute length (30 to 90 seconds) so the section will be deleted. Commercial blocks have few silence marks.
- normal: speech sections are normally longer sections of 5 to 15 minutes and often softer than commercials. Speech blocks have many silence marks. The flat soft tones of speech without shouting is helpful for comfortable sleep.



## results
Save the run summary to the selected output folder. Each record includes the source basename, run date, mode, trimmed duration in seconds,  the output file path, SLR and output length.  The log is kept for each run so the latest result summary remains available for review.

## future
- transcript: create text from the audio. First identify each person and convert their speech to sensible English. Then summarise and output as show notes added to the log.
