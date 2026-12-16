# Single FAT32 partition. All four FreeRTOS images are embedded in bao.bin.
SD_SIZE_MB := 128
SD_LABEL := AGILEX5BAO
SD_PARTITIONS := fat32
SD_FAT_SIZE_MB := 120
SD_FAT_FILES := u-boot.itb bao.bin boot.scr
