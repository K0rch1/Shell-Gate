#pragma once
#include <stdint.h>
int sg_send_fd(int channel, uint8_t slot, int payload);
int sg_read_message(int channel, uint8_t *kind, int *payload);
