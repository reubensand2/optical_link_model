#!/bin/bash

# Check if a command was provided
if [ $# -eq 0 ]; then
    echo "Usage: $0 <command> [arguments...]"
    exit 1
fi

# Run and time the provided command
time "$@"
