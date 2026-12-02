#!/bin/sh
# A stand-in for Evince, for readq's tests.
# Logs its arguments to $FAKE_EVINCE_LOG, then waits $FAKE_EVINCE_SLEEP
# seconds (the time you read).  The page Evince remembers is played by
# the test itself.
echo "$@" >> "$FAKE_EVINCE_LOG"
sleep "${FAKE_EVINCE_SLEEP:-0}"
