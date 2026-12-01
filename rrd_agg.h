#pragma once

// Parser streaming para /api2/json/nodes/{node}/rrddata?timeframe=week
// Proxmox devuelve 336 muestras (30 min) en ~174 kB de JSON. Se pide sin
// comprimir (Accept-Encoding: identity) y se procesa en bloques de 1 kB
// directamente desde HttpContainer: solo se conservan las ultimas 48 muestras
// (24 horas). No hace falta guardar el cuerpo completo ni usar zlib/PSRAM.

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <lvgl.h>

struct RrdSample {
  uint32_t time;
  float cpu;       // 0..1
  float loadavg;
  float maxcpu;
  float memused;   // bytes
  float memtotal;  // bytes
  float netin;     // bytes/s
  float netout;    // bytes/s
  float rootused;  // bytes
  float roottotal; // bytes
};

struct RrdSeries {
  static const uint8_t CAPACITY = 48;
  RrdSample samples[CAPACITY];
  uint8_t count;
  uint8_t head;
  uint32_t last_time;

  RrdSeries() : count(0), head(0), last_time(0) {
    memset(samples, 0, sizeof(samples));
  }

  void clear() {
    count = 0;
    head = 0;
    last_time = 0;
    memset(samples, 0, sizeof(samples));
  }

  void push(const RrdSample &value) {
    if (count > 0 && value.time <= last_time)
      return;
    samples[head] = value;
    head = (head + 1) % CAPACITY;
    if (count < CAPACITY)
      count++;
    last_time = value.time;
  }

  // Orden cronologico: 0 = la mas antigua de las guardadas.
  const RrdSample &at(uint8_t index) const {
    uint8_t start = (uint8_t) ((head + CAPACITY - count) % CAPACITY);
    return samples[(start + index) % CAPACITY];
  }

  const RrdSample *latest() const {
    if (count == 0)
      return nullptr;
    return &at((uint8_t) (count - 1));
  }
};

// Instancias globales: una por nodo Proxmox.
static RrdSeries rrd_r720;
static RrdSeries rrd_r620;

// ---------------------------------------------------------------------------
// Parser incremental de JSON. Se alimenta con los bloques que llegan del
// HttpContainer; el estado se conserva entre bloques.
// ---------------------------------------------------------------------------
class RrdJsonParser {
 public:
  RrdJsonParser()
      : out_(nullptr), ok_(true), in_key_(false), waiting_colon_(false),
        in_number_(false), have_time_(false), key_len_(0), number_len_(0) {
    memset(key_, 0, sizeof(key_));
    memset(number_, 0, sizeof(number_));
    memset(&current_, 0, sizeof(current_));
  }

  bool begin(RrdSeries &out) {
    out_ = &out;
    ok_ = true;
    in_key_ = false;
    waiting_colon_ = false;
    in_number_ = false;
    have_time_ = false;
    key_len_ = 0;
    number_len_ = 0;
    memset(&current_, 0, sizeof(current_));
    return true;
  }

  bool feed(const uint8_t *data, size_t len) {
    if (!ok_ || data == nullptr)
      return ok_;
    for (size_t i = 0; i < len && ok_; i++)
      process_char_((char) data[i]);
    return ok_;
  }

  bool finish() const { return ok_ && out_ != nullptr && out_->count > 0; }

 private:
  void store_number_(const char *text) {
    double value = atof(text);
    if (strcmp(key_, "time") == 0) {
      current_.time = (uint32_t) value;
      have_time_ = true;
    } else if (strcmp(key_, "cpu") == 0) {
      current_.cpu = (float) value;
    } else if (strcmp(key_, "loadavg") == 0) {
      current_.loadavg = (float) value;
    } else if (strcmp(key_, "maxcpu") == 0) {
      current_.maxcpu = (float) value;
    } else if (strcmp(key_, "memused") == 0) {
      current_.memused = (float) value;
    } else if (strcmp(key_, "memtotal") == 0) {
      current_.memtotal = (float) value;
    } else if (strcmp(key_, "netin") == 0) {
      current_.netin = (float) value;
    } else if (strcmp(key_, "netout") == 0) {
      current_.netout = (float) value;
    } else if (strcmp(key_, "rootused") == 0) {
      current_.rootused = (float) value;
    } else if (strcmp(key_, "roottotal") == 0) {
      current_.roottotal = (float) value;
    }
  }

  void finish_sample_() {
    if (have_time_ && out_ != nullptr)
      out_->push(current_);
    memset(&current_, 0, sizeof(current_));
    have_time_ = false;
  }

  void process_char_(char c) {
    if (in_key_) {
      if (c == '\"') {
        key_[key_len_] = '\0';
        in_key_ = false;
        waiting_colon_ = true;
        key_len_ = 0;
      } else if (key_len_ < sizeof(key_) - 1) {
        key_[key_len_++] = c;
      }
      return;
    }

    if (waiting_colon_) {
      if (c == ':') {
        waiting_colon_ = false;
        in_number_ = true;
        number_len_ = 0;
        number_[0] = '\0';
        return;
      }
      if (c == '\"') {
        // Cadena sin valor numerico (por ejemplo "data"). Siguiente clave.
        in_key_ = true;
        key_len_ = 0;
        waiting_colon_ = false;
        return;
      }
      waiting_colon_ = false;
    }

    if (in_number_) {
      bool numeric = (c >= '0' && c <= '9') || c == '-' || c == '+' ||
                     c == '.' || c == 'e' || c == 'E';
      if (numeric) {
        if (number_len_ < sizeof(number_) - 1)
          number_[number_len_++] = c;
        return;
      }

      number_[number_len_] = '\0';
      if (number_len_ > 0)
        store_number_(number_);
      in_number_ = false;
      number_len_ = 0;

      if (c == '}') {
        finish_sample_();
      } else if (c == '\"') {
        in_key_ = true;
        key_len_ = 0;
      }
      return;
    }

    if (c == '\"') {
      in_key_ = true;
      key_len_ = 0;
    } else if (c == '}') {
      finish_sample_();
    }
  }

  RrdSeries *out_;
  bool ok_;
  bool in_key_;
  bool waiting_colon_;
  bool in_number_;
  bool have_time_;
  uint8_t key_len_;
  uint8_t number_len_;
  char key_[16];
  char number_[40];
  RrdSample current_;
};

// ---------------------------------------------------------------------------
// Textos de las graficas.
// ---------------------------------------------------------------------------
inline std::string rrd_rate_text_(float v) {
  char b[24];
  if (v >= 1048576.0f)
    snprintf(b, sizeof(b), "%.1fMB/s", v / 1048576.0f);
  else if (v >= 1024.0f)
    snprintf(b, sizeof(b), "%.0fKB/s", v / 1024.0f);
  else
    snprintf(b, sizeof(b), "%.0fB/s", v);
  return std::string(b);
}

inline std::string rrd_status_text(const RrdSeries &s) {
  char b[24];
  snprintf(b, sizeof(b), "RRD %d/48", (int) s.count);
  return std::string(b);
}

inline std::string rrd_cpu_text(const RrdSeries &s) {
  const RrdSample *v = s.latest();
  if (v == nullptr)
    return std::string("--");
  char b[48];
  snprintf(b, sizeof(b), "%2.0f%%  CARGA %.1f", v->cpu * 100.0f, v->loadavg);
  return std::string(b);
}

inline std::string rrd_mem_text(const RrdSeries &s) {
  const RrdSample *v = s.latest();
  if (v == nullptr)
    return std::string("--");
  float used = v->memused / 1073741824.0f;
  float total = v->memtotal / 1073741824.0f;
  int pct = v->memtotal > 0 ? (int) (v->memused * 100 / v->memtotal) : 0;
  char b[48];
  snprintf(b, sizeof(b), "%.0f/%.0fGB  %d%%", used, total, pct);
  return std::string(b);
}

inline std::string rrd_net_text(const RrdSeries &s) {
  const RrdSample *v = s.latest();
  if (v == nullptr)
    return std::string("--");
  return std::string("IN ") + rrd_rate_text_(v->netin) + "  OUT " + rrd_rate_text_(v->netout);
}

inline std::string rrd_disk_text(const RrdSeries &s) {
  const RrdSample *v = s.latest();
  if (v == nullptr)
    return std::string("--");
  int pct = v->roottotal > 0 ? (int) (v->rootused * 100 / v->roottotal) : 0;
  float free = v->roottotal > 0 ? (v->roottotal - v->rootused) / 1073741824.0f : 0;
  if (free < 0)
    free = 0;
  char b[48];
  snprintf(b, sizeof(b), "%d%%  LIBRE %.0fGB", pct, free);
  return std::string(b);
}

// ---------------------------------------------------------------------------
// Storages del R720xd. La lista se guarda como "id1,id2,..." en un global.
// ---------------------------------------------------------------------------
inline int storage_count(const std::string &ids) {
  if (ids.empty())
    return 0;
  int count = 1;
  for (size_t i = 0; i < ids.size(); i++)
    if (ids[i] == ',')
      count++;
  return count;
}

inline std::string storage_id_at(const std::string &ids, int slot) {
  int count = storage_count(ids);
  if (count <= 0)
    return std::string("ROOTFS");
  int target = ((slot % count) + count) % count;
  int index = 0;
  size_t start = 0;
  for (;;) {
    size_t end = ids.find(',', start);
    if (index == target) {
      if (end == std::string::npos)
        return ids.substr(start);
      return ids.substr(start, end - start);
    }
    if (end == std::string::npos)
      break;
    start = end + 1;
    index++;
  }
  return std::string("ROOTFS");
}

// ---------------------------------------------------------------------------
// Curvas LVGL. Buffers estaticos: LVGL conserva el puntero, asi que no vale
// un vector local. 10 curvas (5 por pagina x 2 Proxmox) + 2 de reserva.
// ---------------------------------------------------------------------------
enum RrdField {
  RRD_CPU = 0,
  RRD_LOAD,
  RRD_MEM,
  RRD_NETIN,
  RRD_NETOUT,
  RRD_DISK,
};

static lv_point_precise_t rrd_line_buf[12][RrdSeries::CAPACITY];

inline float rrd_normalized_(const RrdSeries &s, uint8_t index, uint8_t field) {
  const RrdSample &v = s.at(index);
  switch (field) {
    case RRD_CPU: {
      float x = v.cpu;
      return x < 0 ? 0 : (x > 1 ? 1 : x);
    }
    case RRD_LOAD: {
      float max = 0;
      for (uint8_t i = 0; i < s.count; i++)
        if (s.at(i).loadavg > max)
          max = s.at(i).loadavg;
      return max > 0 ? v.loadavg / (max * 1.15f) : 0;
    }
    case RRD_MEM: {
      float total = v.memtotal > 0 ? v.memtotal : 1;
      float x = v.memused / total;
      return x < 0 ? 0 : (x > 1 ? 1 : x);
    }
    case RRD_NETIN:
    case RRD_NETOUT: {
      float max = 0;
      for (uint8_t i = 0; i < s.count; i++) {
        float x = field == RRD_NETIN ? s.at(i).netin : s.at(i).netout;
        if (x > max)
          max = x;
      }
      float x = field == RRD_NETIN ? v.netin : v.netout;
      return max > 0 ? x / (max * 1.15f) : 0;
    }
    case RRD_DISK: {
      float total = v.roottotal > 0 ? v.roottotal : 1;
      float x = v.rootused / total;
      return x < 0 ? 0 : (x > 1 ? 1 : x);
    }
    default:
      return 0;
  }
}

// slot: 0..11. width/height en pixeles dentro del widget line.
inline void rrd_update_line(lv_obj_t *obj, const RrdSeries &s, uint8_t field,
                            uint8_t slot, float width, float height) {
  if (obj == nullptr || s.count < 2 || slot >= 12)
    return;

  lv_point_precise_t *points = rrd_line_buf[slot];
  for (uint8_t i = 0; i < s.count; i++) {
    float norm = rrd_normalized_(s, i, field);
    if (norm < 0)
      norm = 0;
    if (norm > 1)
      norm = 1;
    points[i].x = (lv_value_precise_t) (i * width / (s.count - 1));
    points[i].y = (lv_value_precise_t) (height - norm * height);
  }
  lv_line_set_points(obj, points, s.count);
}
