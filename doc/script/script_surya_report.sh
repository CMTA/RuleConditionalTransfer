#!/bin/bash
cd '../../'
DIR=$(pwd)
DIR_OUT=${DIR}/docOut/surya_report
if ! [ -d "$DIR_OUT" ]; then
    mkdir -p ./docOut/surya_report
fi
cd './src'
DIR=$(pwd)
for i in $(find . -type f);
do
    filename=${i##*/}
    ext=${i##*.}
    if [[ $ext == 'sol' ]]; then
        npx surya mdreport ../docOut/surya_report/surya_report_$filename.md $i;
    fi
done;
