#pragma once

#include "tvled_bridge.h"

#include <string>

/* 跨编译单元共享线程局部错误文本。 */
void tvled_set_error(const char *message);
void tvled_set_error(const std::string &message);
tvled_status tvled_fail(tvled_status status, const std::string &message);
