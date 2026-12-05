#!/usr/bin/env python3
"""
AquaSense V8 — Fish Freshness Classifier (GCP Vertex AI / GCE GPU Training Script)
Converted from AquaSense_V8_1_CV_Training.ipynb for headless GPU execution on GCP.

Pipeline:
1. Reads <data_dir>/{EYES,GILLS,SCALES}/{FRESH,MODERATE,SPOILED}
2. Perceptual-hash duplicate grouping & label-conflict removal
3. 5-fold StratifiedGroupKFold cross-validation (no copy leakage across folds)
4. Backbone bake-off (EfficientNetV2B0, ConvNeXtTiny), TTA check, temperature calibration,
   and "Inconclusive" confidence threshold fitting on out-of-fold logits
5. Final model trained on all photos per part, exported to TFLite (fp16 + int8_dynamic),
   verified against Keras, plus labels.txt, metadata.json, summary.csv, and aquasense_classifier.dart
6. Bundles everything into AquaSense_V8_<STAMP>.zip and copies to <out_dir>
"""

import argparse
import gc
import json
import math
import os
import shutil
import time
import warnings
import zipfile
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from PIL import Image, ImageFilter, ImageOps
import imagehash
from scipy.optimize import minimize_scalar
from scipy.special import softmax
from sklearn.metrics import (
    ConfusionMatrixDisplay,
    accuracy_score,
    balanced_accuracy_score,
    classification_report,
    confusion_matrix,
    f1_score,
)
from sklearn.model_selection import StratifiedGroupKFold

import tensorflow as tf
import keras
from keras import layers

warnings.filterwarnings("ignore")
tf.get_logger().setLevel("ERROR")

# ============================================================
# Constants & Defaults
# ============================================================
SEED = 42
PARTS = ["EYES", "GILLS", "SCALES"]
CLASS_DIRS = ["FRESH", "MODERATE", "SPOILED"]
CLASS_NAMES = ["Fresh", "Moderate", "Spoiled"]
NUM_CLASSES = len(CLASS_NAMES)
IMG_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".heic"}

CACHE_SIZE = 320
BACKBONES = {
    "EfficientNetV2B0": dict(size=224, ft_lr=3e-4, head_lr=1e-3),
    "EfficientNetV2B2": dict(size=260, ft_lr=2e-4, head_lr=1e-3),
    "EfficientNetV2S": dict(size=300, ft_lr=2e-4, head_lr=1e-3),
    "ConvNeXtTiny": dict(size=224, ft_lr=1e-4, head_lr=1e-3),
}

BACKBONE_FN = {
    "EfficientNetV2B0": lambda s: keras.applications.EfficientNetV2B0(
        include_top=False, weights="imagenet", input_shape=(s, s, 3), include_preprocessing=True
    ),
    "EfficientNetV2B2": lambda s: keras.applications.EfficientNetV2B2(
        include_top=False, weights="imagenet", input_shape=(s, s, 3), include_preprocessing=True
    ),
    "EfficientNetV2S": lambda s: keras.applications.EfficientNetV2S(
        include_top=False, weights="imagenet", input_shape=(s, s, 3), include_preprocessing=True
    ),
    "ConvNeXtTiny": lambda s: keras.applications.ConvNeXtTiny(
        include_top=False, weights="imagenet", input_shape=(s, s, 3), include_preprocessing=True
    ),
}

BATCH_SIZE = 32
HEAD_EPOCHS = 6
FT_EPOCHS = 24
UNFREEZE_FRACTION = 0.75
WEIGHT_DECAY = 0.05
LABEL_SMOOTHING = 0.1
DROPOUT = 0.3
MIX_PROB = 0.5
PHASH_MAX_DIST = 6
TARGET_ACCEPTED_ACC = 0.95
AUTOTUNE = tf.data.AUTOTUNE


def parse_args():
    p = argparse.ArgumentParser(description="AquaSense V8 CV Training & TFLite Export")
    p.add_argument("--data-dir", required=True, help="Path to AquaSense_Training_Dataset (local or /gcs/...)")
    p.add_argument("--out-dir", required=True, help="Output directory for models & zip (local or /gcs/...)")
    p.add_argument("--cache-dir", default="/tmp/aquasense_cache", help="Local cache directory")
    p.add_argument("--backbones", default="EfficientNetV2B0,ConvNeXtTiny",
                   help="Comma-separated backbones (default: EfficientNetV2B0,ConvNeXtTiny)")
    p.add_argument("--cv-folds", type=int, default=5, help="Number of grouped CV folds")
    p.add_argument("--skip-cv", action="store_true", help="Skip CV and train final models directly")
    p.add_argument("--fast-mode", action="store_true", help="Quick smoke test (1 backbone, 3 folds, few epochs)")
    return p.parse_args()


# ============================================================
# Dataset indexing, decoding & perceptual-hash grouping
# ============================================================
def index_part(data_root: Path, part: str) -> pd.DataFrame:
    rows = []
    for cid, cdir in enumerate(CLASS_DIRS):
        folder = data_root / part / cdir
        if not folder.exists():
            print(f"  !! missing folder: {folder}")
            continue
        for p in sorted(folder.rglob("*")):
            if p.is_file() and p.suffix.lower() in IMG_EXTS:
                rows.append(dict(part=part, path=str(p), class_id=cid, label=CLASS_NAMES[cid]))
    return pd.DataFrame(rows)


def load_one(path: str):
    try:
        with Image.open(path) as im:
            im.draft("RGB", (CACHE_SIZE * 2, CACHE_SIZE * 2))
            im = ImageOps.exif_transpose(im).convert("RGB")
            ph = imagehash.phash(im, hash_size=8)
            gray = im.convert("L").resize((256, 256), Image.Resampling.BILINEAR)
            g = np.asarray(gray, np.float32)
            blur = float(np.asarray(gray.filter(ImageFilter.FIND_EDGES), np.float32).var())
            arr = np.asarray(im.resize((CACHE_SIZE, CACHE_SIZE), Image.Resampling.BILINEAR), np.uint8)
            return arr, int(str(ph), 16), float(g.mean()), blur
    except Exception as e:
        print("  skip (unreadable):", path, "|", e)
        return None


def decode_part(part: str, df: pd.DataFrame, cache_dir: Path):
    cache = cache_dir / f"{part}_{CACHE_SIZE}.npz"
    if cache.exists():
        z = np.load(cache, allow_pickle=True)
        if list(z["paths"]) == list(df["path"]):
            print(f"{part}: loaded cache")
            return z["X"], z["hashes"].astype(np.uint64), z["bright"], z["blur"], z["ok"]
    t = time.time()
    with ThreadPoolExecutor(16) as ex:
        res = list(ex.map(load_one, df["path"]))
    ok = np.array([r is not None for r in res])
    X = np.stack([r[0] for r in res if r is not None])
    hashes = np.array([r[1] for r in res if r is not None], dtype=np.uint64)
    bright = np.array([r[2] for r in res if r is not None], np.float32)
    blur = np.array([r[3] for r in res if r is not None], np.float32)
    np.savez(cache, X=X, hashes=hashes, bright=bright, blur=blur, ok=ok, paths=np.array(df["path"]))
    print(f"{part}: decoded {len(X)} images in {time.time()-t:.0f}s -> {X.shape}")
    return X, hashes, bright, blur, ok


def phash_groups(hashes: np.ndarray, max_dist: int) -> np.ndarray:
    n = len(hashes)
    parent = np.arange(n)

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    bits = np.unpackbits(hashes.view(np.uint8).reshape(n, 8), axis=1).astype(np.uint8)
    for i in range(n):
        d = np.count_nonzero(bits[i + 1:] != bits[i], axis=1)
        for j in np.nonzero(d <= max_dist)[0] + i + 1:
            ri, rj = find(i), find(j)
            if ri != rj:
                parent[rj] = ri
    return np.array([find(i) for i in range(n)])


# ============================================================
# tf.data pipelines
# ============================================================
def augment_one(img, size):
    img = tf.cast(img, tf.float32)
    shape = tf.shape(img)
    begin, crop, _ = tf.image.sample_distorted_bounding_box(
        shape,
        bounding_boxes=tf.constant([[[0.0, 0.0, 1.0, 1.0]]]),
        min_object_covered=0.55,
        aspect_ratio_range=(0.8, 1.25),
        area_range=(0.55, 1.0),
        max_attempts=10,
        use_image_if_no_bounding_boxes=True,
    )
    img = tf.slice(img, begin, crop)
    img = tf.image.resize(img, (size, size), method="bilinear")
    img = tf.image.random_flip_left_right(img)
    img = tf.image.random_flip_up_down(img)
    img = tf.image.rot90(img, tf.random.uniform([], 0, 4, tf.int32))
    img = tf.image.random_brightness(img, 0.12 * 255.0)
    img = tf.image.random_contrast(img, 0.85, 1.15)
    img = tf.image.random_saturation(img, 0.9, 1.1)
    img = tf.clip_by_value(img, 0.0, 255.0)
    img = tf.cond(
        tf.random.uniform([]) < 0.3,
        lambda: tf.image.random_jpeg_quality(img / 255.0, 60, 95) * 255.0,
        lambda: img,
    )
    img = tf.ensure_shape(img, (size, size, 3))
    return img


def _beta(alpha, n):
    a = tf.random.gamma([n], alpha)
    b = tf.random.gamma([n], alpha)
    return a / (a + b)


def mix_batch(x, y):
    n = tf.shape(x)[0]
    perm = tf.random.shuffle(tf.range(n))
    x2, y2 = tf.gather(x, perm), tf.gather(y, perm)
    r = tf.random.uniform([])

    def mixup():
        lam = _beta(0.2, n)
        lx = tf.reshape(lam, [-1, 1, 1, 1])
        ly = tf.reshape(lam, [-1, 1])
        return lx * x + (1 - lx) * x2, ly * y + (1 - ly) * y2

    def cutmix():
        lam = _beta(1.0, 1)[0]
        H, W = tf.shape(x)[1], tf.shape(x)[2]
        ch = tf.cast(tf.cast(H, tf.float32) * tf.sqrt(1 - lam), tf.int32)
        cw = tf.cast(tf.cast(W, tf.float32) * tf.sqrt(1 - lam), tf.int32)
        cy = tf.random.uniform([], 0, H, tf.int32)
        cx = tf.random.uniform([], 0, W, tf.int32)
        y0, y1 = tf.clip_by_value(cy - ch // 2, 0, H), tf.clip_by_value(cy + ch // 2, 0, H)
        x0, x1 = tf.clip_by_value(cx - cw // 2, 0, W), tf.clip_by_value(cx + cw // 2, 0, W)
        rows = tf.logical_and(tf.range(H) >= y0, tf.range(H) < y1)
        cols = tf.logical_and(tf.range(W) >= x0, tf.range(W) < x1)
        mask = tf.cast(tf.logical_and(rows[:, None], cols[None, :]), tf.float32)[None, :, :, None]
        area = tf.reduce_sum(mask) / tf.cast(H * W, tf.float32)
        return x * (1 - mask) + x2 * mask, (1 - area) * y + area * y2

    return tf.cond(r < MIX_PROB / 2, mixup, lambda: tf.cond(r < MIX_PROB, cutmix, lambda: (x, y)))


def make_train_ds(X, y, size):
    per_class = []
    for c in range(NUM_CLASSES):
        Xc, yc = X[y == c], y[y == c]
        if len(Xc) == 0:
            continue
        per_class.append(
            tf.data.Dataset.from_tensor_slices((Xc, yc))
            .shuffle(len(Xc), seed=SEED + c, reshuffle_each_iteration=True)
            .repeat()
        )
    ds = tf.data.Dataset.sample_from_datasets(
        per_class, weights=[1 / len(per_class)] * len(per_class), seed=SEED
    )
    ds = ds.map(lambda a, b: (augment_one(a, size), tf.one_hot(b, NUM_CLASSES)), num_parallel_calls=AUTOTUNE)
    ds = ds.batch(BATCH_SIZE, drop_remainder=True).map(mix_batch, num_parallel_calls=AUTOTUNE)
    return ds.prefetch(AUTOTUNE)


def make_eval_ds(X, size, flip=False):
    def prep(a):
        a = tf.image.resize(tf.cast(a, tf.float32), (size, size), method="bilinear")
        return tf.image.flip_left_right(a) if flip else a

    return tf.data.Dataset.from_tensor_slices(X).map(prep, num_parallel_calls=AUTOTUNE).batch(BATCH_SIZE).prefetch(AUTOTUNE)


def resize_np(X, size):
    return tf.image.resize(tf.cast(X, tf.float32), (size, size), method="bilinear").numpy()


# ============================================================
# Model factory & two-stage fine-tuning
# ============================================================
def build_model(name, size):
    base = BACKBONE_FN[name](size)
    base.trainable = False
    inp = keras.Input((size, size, 3), name="image")
    x = base(inp, training=False)
    x = layers.GlobalAveragePooling2D(name="gap")(x)
    if name.startswith("ConvNeXt"):
        x = layers.LayerNormalization(epsilon=1e-6, name="head_ln")(x)
    x = layers.Dropout(DROPOUT, name="head_dropout")(x)
    logits = layers.Dense(NUM_CLASSES, dtype="float32", name="logits")(x)
    return keras.Model(inp, logits, name=f"aquasense_{name}"), base


def compile_model(model, lr_schedule):
    opt = keras.optimizers.AdamW(learning_rate=lr_schedule, weight_decay=WEIGHT_DECAY, clipnorm=1.0)
    model.compile(
        optimizer=opt,
        loss=keras.losses.CategoricalCrossentropy(from_logits=True, label_smoothing=LABEL_SMOOTHING),
        metrics=[keras.metrics.CategoricalAccuracy(name="categorical_accuracy")],
    )


class EpochLog(keras.callbacks.Callback):
    def __init__(self, Xh, yh, size, every=4):
        super().__init__()
        self.Xh, self.yh, self.size, self.every, self.rows = Xh, yh, size, every, []

    def on_epoch_end(self, epoch, logs=None):
        n = len(self.rows) + 1
        row = dict(epoch=n, loss=logs.get("loss"), train_acc=logs.get("categorical_accuracy"))
        if self.Xh is not None and (n % self.every == 0):
            p = np.argmax(self.model.predict(make_eval_ds(self.Xh, self.size), verbose=0), 1)
            row["heldout_macro_f1"] = f1_score(self.yh, p, average="macro")
        self.rows.append(row)


def train_recipe(name, X_tr, y_tr, head_epochs, ft_epochs, X_ho=None, y_ho=None, tag=""):
    cfg = BACKBONES[name]
    size = cfg["size"]
    keras.backend.clear_session()
    gc.collect()
    keras.utils.set_random_seed(SEED)
    model, base = build_model(name, size)
    ds = make_train_ds(X_tr, y_tr, size)
    steps = max(1, math.ceil(len(y_tr) / BATCH_SIZE))
    log = EpochLog(X_ho, y_ho, size)

    compile_model(model, cfg["head_lr"])
    model.fit(ds, epochs=head_epochs, steps_per_epoch=steps, callbacks=[log], verbose=0)

    base.trainable = True
    cut = int(len(base.layers) * (1 - UNFREEZE_FRACTION))
    for i, layer in enumerate(base.layers):
        layer.trainable = (i >= cut) and not isinstance(layer, layers.BatchNormalization)
    total = ft_epochs * steps
    sched = keras.optimizers.schedules.CosineDecay(
        initial_learning_rate=cfg["ft_lr"] / 20,
        decay_steps=max(1, total - 2 * steps),
        warmup_target=cfg["ft_lr"],
        warmup_steps=2 * steps,
        alpha=0.01,
    )
    compile_model(model, sched)
    model.fit(ds, epochs=ft_epochs, steps_per_epoch=steps, callbacks=[log], verbose=0)
    h = pd.DataFrame(log.rows)
    last = (
        h["heldout_macro_f1"].dropna().iloc[-1]
        if "heldout_macro_f1" in h and h["heldout_macro_f1"].notna().any()
        else float("nan")
    )
    print(f"   {tag} done | final train acc {h['train_acc'].iloc[-1]:.3f} | held-out macro-F1 {last:.3f}", flush=True)
    return model, h


def predict_logits(model, X, size, tta):
    l = model.predict(make_eval_ds(X, size), verbose=0)
    if tta:
        l = (l + model.predict(make_eval_ds(X, size, flip=True), verbose=0)) / 2
    return l.astype(np.float64)


# ============================================================
# Step 9 — Backbone selection, temperature calibration & threshold
# ============================================================
def fit_temperature(logits: np.ndarray, y: np.ndarray) -> float:
    def nll(T):
        probs = softmax(logits / T, axis=1)
        p = np.clip(probs[np.arange(len(y)), y], 1e-12, 1.0)
        return float(-np.mean(np.log(p)))

    res = minimize_scalar(nll, bounds=(0.25, 5.0), method="bounded")
    return float(res.x) if res.success else 1.0


def fit_threshold(probs: np.ndarray, y: np.ndarray, target_acc: float = TARGET_ACCEPTED_ACC):
    conf = probs.max(axis=1)
    pred = probs.argmax(axis=1)
    best_thr, best_cov, best_acc = 0.60, float((conf >= 0.60).mean()), 0.0
    if (conf >= 0.60).any():
        best_acc = float((pred[conf >= 0.60] == y[conf >= 0.60]).mean())
    for thr in np.linspace(0.40, 0.98, 59):
        mask = conf >= thr
        if mask.sum() < max(5, int(0.1 * len(y))):
            continue
        acc = float((pred[mask] == y[mask]).mean())
        cov = float(mask.mean())
        if acc >= target_acc:
            best_thr, best_cov, best_acc = float(round(thr, 3)), round(cov, 4), round(acc, 4)
            break
    return best_thr, dict(threshold=best_thr, coverage=round(best_cov, 4), accepted_accuracy=round(best_acc, 4))


def evaluate_part_cv(part: str, df: pd.DataFrame, cv_part: dict, part_dir: Path) -> dict:
    y = df["class_id"].values
    groups = df["group"].values
    bakeoff = {}
    best_name, best_f1, best_tta, best_logits = None, -1.0, False, None

    for name, res in cv_part.items():
        f1_no = float(f1_score(y, res["oof"].argmax(1), average="macro"))
        f1_tta = float(f1_score(y, res["oof_tta"].argmax(1), average="macro"))
        bakeoff[name] = dict(macro_f1=round(f1_no, 4), macro_f1_tta=round(f1_tta, 4), minutes=round(res["minutes"], 2))
        use_tta = f1_tta > f1_no + 0.002
        score = f1_tta if use_tta else f1_no
        if score > best_f1:
            best_name, best_f1, best_tta = name, score, use_tta
            best_logits = res["oof_tta"] if use_tta else res["oof"]

    T = fit_temperature(best_logits, y)
    probs = softmax(best_logits / T, axis=1)
    pred = probs.argmax(1)

    img_metrics = dict(
        accuracy=round(float(accuracy_score(y, pred)), 4),
        balanced_accuracy=round(float(balanced_accuracy_score(y, pred)), 4),
        macro_f1=round(float(f1_score(y, pred, average="macro")), 4),
    )

    # Photo-level (group-averaged probabilities)
    g_y, g_pred = [], []
    for gid in np.unique(groups):
        idx = np.nonzero(groups == gid)[0]
        g_y.append(int(y[idx[0]]))
        g_pred.append(int(probs[idx].mean(axis=0).argmax()))
    photo_metrics = dict(
        accuracy=round(float(accuracy_score(g_y, g_pred)), 4),
        balanced_accuracy=round(float(balanced_accuracy_score(g_y, g_pred)), 4),
        macro_f1=round(float(f1_score(g_y, g_pred, average="macro")), 4),
    )

    thr, fallback_metrics = fit_threshold(probs, y)
    quality = dict(
        min_brightness=float(np.percentile(df["bright"], 1)),
        max_brightness=float(np.percentile(df["bright"], 99)),
        min_edge_variance=float(np.percentile(df["blur"], 1)),
    )

    # Save confusion matrix plot & classification report
    part_dir.mkdir(parents=True, exist_ok=True)
    cm = confusion_matrix(y, pred, labels=list(range(NUM_CLASSES)))
    fig, ax = plt.subplots(figsize=(5, 4))
    ConfusionMatrixDisplay(cm, display_labels=CLASS_NAMES).plot(ax=ax, cmap="Blues", colorbar=False)
    ax.set_title(f"{part} — {best_name} (OOF acc={img_metrics['accuracy']:.3f}, F1={img_metrics['macro_f1']:.3f})")
    plt.tight_layout()
    fig.savefig(part_dir / f"{part.lower()}_oof_confusion_matrix.png", dpi=150)
    plt.close(fig)

    rep = classification_report(y, pred, target_names=CLASS_NAMES, digits=4)
    (part_dir / f"{part.lower()}_oof_report.txt").write_text(rep)

    print(
        f"[{part}] WINNER: {best_name} (TTA={best_tta}, T={T:.3f}) | "
        f"img acc={img_metrics['accuracy']:.4f} F1={img_metrics['macro_f1']:.4f} | "
        f"photo acc={photo_metrics['accuracy']:.4f} | thr={thr} cov={fallback_metrics['coverage']}",
        flush=True,
    )
    return dict(
        backbone=best_name,
        size=BACKBONES[best_name]["size"],
        T=T,
        use_tta=best_tta,
        threshold=thr,
        quality=quality,
        cv=img_metrics,
        cv_photo_level=photo_metrics,
        cv_fallback=fallback_metrics,
        bakeoff=bakeoff,
    )


# ============================================================
# Export to TFLite & Dart helper
# ============================================================
def make_export_model(trained, name, size, T, tta):
    m32, _ = build_model(name, size)
    m32.set_weights(trained.get_weights())
    inp = keras.Input((size, size, 3), name="image")
    logits = m32(inp)
    if tta:
        logits = (logits + m32(keras.ops.flip(inp, axis=2))) / 2.0
    probs = layers.Activation("softmax", name="probabilities")(logits / T)
    return keras.Model(inp, probs, name=f"aquasense_export_{name}")


def to_tflite(model, out_path: Path, mode: str) -> Path:
    sm_dir = str(out_path.with_suffix("")) + "_savedmodel"
    try:
        model.export(sm_dir, verbose=False)
    except Exception:
        tf.saved_model.save(model, sm_dir)
    conv = tf.lite.TFLiteConverter.from_saved_model(sm_dir)
    conv.optimizations = [tf.lite.Optimize.DEFAULT]
    if mode == "fp16":
        conv.target_spec.supported_types = [tf.float16]
    out_path.write_bytes(conv.convert())
    shutil.rmtree(sm_dir, ignore_errors=True)
    return out_path


def tflite_predict(path: Path, X: np.ndarray) -> np.ndarray:
    it = tf.lite.Interpreter(model_path=str(path), num_threads=4)
    it.allocate_tensors()
    i, o = it.get_input_details()[0], it.get_output_details()[0]
    out = []
    for x in X:
        it.set_tensor(i["index"], x[None].astype(np.float32))
        it.invoke()
        out.append(it.get_tensor(o["index"])[0])
    return np.array(out)


DART_HELPER = r"""
// aquasense_classifier.dart — generated by AquaSense V8 GCP pipeline
// pubspec.yaml:  tflite_flutter: ^0.11.0   image: ^4.2.0
// assets:        assets/models/<part>/aquasense_<part>_v8_fp16.tflite, labels.txt, metadata.json
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

class FreshnessResult {
  final String decision;            // Fresh / Moderate / Spoiled / Inconclusive / Retake
  final Map<String, double> probs;
  final double confidence;
  FreshnessResult(this.decision, this.probs, this.confidence);
}

class AquaSenseClassifier {
  late Interpreter _interpreter;
  late List<String> _labels;
  late Map<String, dynamic> _meta;
  late int _size;

  /// part = 'eyes' | 'gills' | 'scales'
  static Future<AquaSenseClassifier> load(String part) async {
    final c = AquaSenseClassifier();
    final base = 'assets/models/$part';
    c._meta = jsonDecode(await rootBundle.loadString('$base/metadata.json'));
    c._labels = (await rootBundle.loadString('$base/labels.txt'))
        .split('\n').where((s) => s.trim().isNotEmpty).toList();
    c._size = c._meta['input']['shape'][1];
    final options = InterpreterOptions()..threads = 4;
    for (final f in List<String>.from(c._meta['fallback_order'])) {
      try {
        c._interpreter = await Interpreter.fromAsset('$base/$f', options: options);
        return c;
      } catch (_) {}
    }
    throw Exception('No AquaSense model could be loaded for $part');
  }

  FreshnessResult classify(File photo) {
    final decoded = img.decodeImage(photo.readAsBytesSync());
    if (decoded == null) return FreshnessResult('Retake', {}, 0);
    final oriented = img.bakeOrientation(decoded);

    final q = _meta['decision_rules']['1_quality_gate'];
    final g = img.grayscale(img.copyResize(oriented, width: 256, height: 256));
    double sum = 0; for (final p in g) { sum += p.r; }
    final mean = sum / (256 * 256);
    if (mean < q['min_brightness'] || mean > q['max_brightness']) {
      return FreshnessResult('Retake', {}, 0);
    }

    final r = img.copyResize(oriented, width: _size, height: _size,
        interpolation: img.Interpolation.average);
    final input = List.generate(1, (_) => List.generate(_size, (y) =>
        List.generate(_size, (x) { final p = r.getPixel(x, y);
          return [p.r.toDouble(), p.g.toDouble(), p.b.toDouble()]; })));
    final output = List.generate(1, (_) => List.filled(_labels.length, 0.0));
    _interpreter.run(input, output);

    final probs = <String, double>{};
    for (var i = 0; i < _labels.length; i++) { probs[_labels[i]] = output[0][i]; }
    final conf = output[0].reduce(math.max);
    final idx = output[0].indexOf(conf);
    final thr = (_meta['decision_rules']['2_confidence']['threshold'] as num).toDouble();
    return FreshnessResult(conf < thr ? 'Inconclusive' : _labels[idx], probs, conf);
  }

  static String fuse(List<FreshnessResult> results) {
    final valid = results.where((r) => r.probs.isNotEmpty).toList();
    if (valid.isEmpty) return 'Retake';
    final keys = valid.first.probs.keys.toList();
    final avg = {for (final k in keys) k: valid.map((r) => r.probs[k]!).reduce((a, b) => a + b) / valid.length};
    return avg.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }

  void close() => _interpreter.close();
}
""".strip() + "\n"


def main():
    args = parse_args()

    try:
        from pillow_heif import register_heif_opener
        register_heif_opener()
    except Exception:
        pass

    keras.utils.set_random_seed(SEED)
    gpus = tf.config.list_physical_devices("GPU")
    for g in gpus:
        try:
            tf.config.experimental.set_memory_growth(g, True)
        except Exception:
            pass
    use_mp = bool(gpus)
    keras.mixed_precision.set_global_policy("mixed_float16" if use_mp else "float32")

    print(f"TensorFlow {tf.__version__} | Keras {keras.__version__} | GPU: {gpus} | MP: {use_mp}", flush=True)

    run_backbones = [b.strip() for b in args.backbones.split(",") if b.strip()]
    cv_folds = args.cv_folds
    head_epochs, ft_epochs = HEAD_EPOCHS, FT_EPOCHS
    if args.fast_mode:
        run_backbones = ["EfficientNetV2B0"]
        cv_folds, head_epochs, ft_epochs = 3, 2, 3

    stamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    data_root = Path(args.data_dir)
    cache_dir = Path(args.cache_dir)
    out_local = Path(f"/tmp/AquaSense_V8_{stamp}")
    out_target = Path(args.out_dir) / stamp

    cache_dir.mkdir(parents=True, exist_ok=True)
    out_local.mkdir(parents=True, exist_ok=True)

    print(f"Data: {data_root} | Backbones: {run_backbones} | CV folds: {cv_folds} | Skip CV: {args.skip_cv}", flush=True)

    # Step 3 & 4 — Index, decode, dedupe
    data = {}
    audit_rows = []
    for part in PARTS:
        df = index_part(data_root, part)
        print(f"{part:7s} total={len(df):5d} |", df["label"].value_counts().reindex(CLASS_NAMES).fillna(0).astype(int).to_dict(), flush=True)
        if len(df) == 0:
            continue
        X, hashes, bright, blur, ok = decode_part(part, df, cache_dir)
        df = df[ok].reset_index(drop=True)
        df["bright"], df["blur"] = bright, blur
        df["group"] = phash_groups(hashes, PHASH_MAX_DIST)

        conflict = df.groupby("group")["class_id"].transform("nunique") > 1
        if conflict.any():
            print(f"  {part}: dropping {conflict.sum()} images with conflicting near-duplicate labels", flush=True)
        keep = ~conflict.values
        df, X = df[keep].reset_index(drop=True), X[keep]
        n_groups = df["group"].nunique()
        print(f"{part}: {len(df)} images in {n_groups} unique-photo groups ({len(df)-n_groups} near-duplicates)", flush=True)
        data[part] = dict(df=df, X=X)

        for c in CLASS_NAMES:
            sub = df[df.label == c]
            audit_rows.append(dict(
                part=part, cls=c, images=len(sub),
                distinct_photos=sub["group"].nunique(),
                copies_per_photo=round(len(sub) / max(1, sub["group"].nunique()), 1),
            ))

    if not data:
        raise RuntimeError(f"No images found under {data_root}! Expected {PARTS}/{CLASS_DIRS}.")

    audit_df = pd.DataFrame(audit_rows)
    print("\nDataset Audit:\n", audit_df.to_string(index=False), flush=True)
    audit_df.to_csv(out_local / "dataset_audit.csv", index=False)

    # Step 5 — Grouped stratified CV folds
    for part, d in data.items():
        df = d["df"]
        y, g = df["class_id"].values, df["group"].values
        n_folds = min(cv_folds, int(df.groupby("class_id")["group"].nunique().max()))
        fold = np.full(len(df), -1)
        for k, (_, te) in enumerate(StratifiedGroupKFold(n_folds, shuffle=True, random_state=SEED).split(np.arange(len(df)), y, g)):
            fold[te] = k
        df["fold"] = fold
        for k in range(n_folds):
            assert not (set(g[fold == k]) & set(g[fold != k]))
        d["n_folds"] = n_folds

    # Step 8 & 9 — Cross-validation & calibration
    final_cfg = {}
    if not args.skip_cv:
        for part, d in data.items():
            df = d["df"]
            y = df["class_id"].values
            fold = df["fold"].values
            cv_part = {}
            for name in run_backbones:
                size = BACKBONES[name]["size"]
                t0 = time.time()
                oof = np.zeros((len(df), NUM_CLASSES))
                oof_tta = np.zeros_like(oof)
                print(f"\n[{part} | {name} @ {size}px] {d['n_folds']}-fold grouped CV", flush=True)
                for k in range(d["n_folds"]):
                    tr, te = np.nonzero(fold != k)[0], np.nonzero(fold == k)[0]
                    keras.mixed_precision.set_global_policy("mixed_float16" if use_mp else "float32")
                    model, _ = train_recipe(name, d["X"][tr], y[tr], head_epochs, ft_epochs, d["X"][te], y[te], tag=f"fold {k+1}/{d['n_folds']}")
                    oof[te] = predict_logits(model, d["X"][te], size, False)
                    oof_tta[te] = predict_logits(model, d["X"][te], size, True)
                    del model
                    gc.collect()
                mins = (time.time() - t0) / 60
                cv_part[name] = dict(oof=oof, oof_tta=oof_tta, minutes=mins)
                p = oof.argmax(1)
                print(f"[{part} | {name}] OOF acc={accuracy_score(y, p):.4f} | macro-F1={f1_score(y, p, average='macro'):.4f} | {mins:.1f} min", flush=True)
            final_cfg[part] = evaluate_part_cv(part, df, cv_part, out_local / part)
    else:
        name = run_backbones[0]
        for part, d in data.items():
            df = d["df"]
            final_cfg[part] = dict(
                backbone=name,
                size=BACKBONES[name]["size"],
                T=1.0,
                use_tta=False,
                threshold=0.60,
                quality=dict(
                    min_brightness=float(np.percentile(df["bright"], 1)),
                    max_brightness=float(np.percentile(df["bright"], 99)),
                    min_edge_variance=float(np.percentile(df["blur"], 1)),
                ),
                cv=dict(accuracy=None, balanced_accuracy=None, macro_f1=None),
                cv_photo_level=dict(accuracy=None, balanced_accuracy=None, macro_f1=None),
                cv_fallback=dict(threshold=0.60, coverage=None, accepted_accuracy=None),
                bakeoff={},
            )

    # Step 10 — Train FINAL model on ALL photos & export TFLite
    exports = {}
    for part, f in final_cfg.items():
        d = data[part]
        df = d["df"]
        y = df["class_id"].values
        name, size = f["backbone"], f["size"]
        part_dir = out_local / part
        part_dir.mkdir(parents=True, exist_ok=True)
        print(f"\n[{part}] Training FINAL {name} on all {len(y)} images ({df['group'].nunique()} distinct photos)", flush=True)
        keras.mixed_precision.set_global_policy("mixed_float16" if use_mp else "float32")
        final_model, _ = train_recipe(name, d["X"], y, head_epochs, ft_epochs, tag="final")

        keras.mixed_precision.set_global_policy("float32")
        exp = make_export_model(final_model, name, size, f["T"], f["use_tta"])
        vidx = np.random.default_rng(SEED).choice(len(y), size=min(150, len(y)), replace=False)
        Xv = resize_np(d["X"][vidx], size)
        p_keras = exp.predict(Xv, batch_size=BATCH_SIZE, verbose=0)
        exp.save(part_dir / f"aquasense_{part.lower()}_v8.keras")

        files = {}
        for mode in ("fp16", "int8_dynamic"):
            path = to_tflite(exp, part_dir / f"aquasense_{part.lower()}_v8_{mode}.tflite", mode)
            p_tfl = tflite_predict(path, Xv)
            agree = float((p_tfl.argmax(1) == p_keras.argmax(1)).mean())
            files[mode] = dict(
                file=path.name,
                size_mb=round(path.stat().st_size / 1e6, 2),
                agreement_with_keras=round(agree, 4),
                max_prob_diff=round(float(np.abs(p_tfl - p_keras).max()), 4),
            )
            print(f"   {mode:13s} {files[mode]['size_mb']:6.2f} MB | agreement with Keras {agree:.4f}", flush=True)
        primary = "fp16" if files["fp16"]["agreement_with_keras"] >= 0.99 else "int8_dynamic"
        del final_model, exp
        gc.collect()

        (part_dir / "labels.txt").write_text("\n".join(CLASS_NAMES) + "\n")
        meta = {
            "model": f"AquaSense V8 {part.title()}",
            "part": part,
            "created_utc": stamp,
            "backbone": name,
            "primary_tflite": files[primary]["file"],
            "tflite_variants": files,
            "fallback_order": [files[primary]["file"]] + [v["file"] for k, v in files.items() if k != primary],
            "input": {
                "name": "image",
                "shape": [1, size, size, 3],
                "dtype": "float32",
                "color_order": "RGB",
                "pixel_range": [0, 255],
                "resize": f"stretch whole photo to {size}x{size} (bilinear/average), apply EXIF orientation first",
                "normalization": "inside the model — do NOT divide by 255 or subtract mean in the app",
            },
            "output": {
                "name": "probabilities",
                "shape": [1, NUM_CLASSES],
                "meaning": "calibrated softmax probabilities",
                "labels": CLASS_NAMES,
            },
            "calibration_temperature": round(f["T"], 4),
            "flip_tta_baked_in": f["use_tta"],
            "decision_rules": {
                "1_quality_gate": {
                    **{k: round(v, 2) for k, v in f["quality"].items()},
                    "on_fail": "RETAKE — photo too dark, too bright or blurry",
                },
                "2_confidence": {
                    "threshold": f["threshold"],
                    "rule": "if max probability < threshold -> INCONCLUSIVE (retake / check another part)",
                },
                "3_otherwise": "report argmax label",
            },
            "expected_accuracy_cross_validated": {
                "image_level": f["cv"],
                "photo_level": f["cv_photo_level"],
                "with_inconclusive": f["cv_fallback"],
            },
            "training_data": {
                "images": int(len(y)),
                "distinct_photos": int(df["group"].nunique()),
                "distinct_photos_per_class": audit_df[audit_df.part == part].set_index("cls")["distinct_photos"].to_dict(),
            },
            "bakeoff_cv_macro_f1": f["bakeoff"],
        }
        (part_dir / "metadata.json").write_text(json.dumps(meta, indent=2, default=int))
        exports[part] = meta

    summary = pd.DataFrame([{
        "part": p,
        "backbone": m["backbone"],
        "input": m["input"]["shape"][1],
        "distinct_photos": m["training_data"]["distinct_photos"],
        "CV_acc": m["expected_accuracy_cross_validated"]["image_level"]["accuracy"],
        "CV_macroF1": m["expected_accuracy_cross_validated"]["image_level"]["macro_f1"],
        "CV_photo_acc": m["expected_accuracy_cross_validated"]["photo_level"]["accuracy"],
        "coverage@thr": m["expected_accuracy_cross_validated"]["with_inconclusive"]["coverage"],
        "acc@thr": m["expected_accuracy_cross_validated"]["with_inconclusive"]["accepted_accuracy"],
        "tflite": m["primary_tflite"],
    } for p, m in exports.items()])
    summary.to_csv(out_local / "summary.csv", index=False)
    (out_local / "aquasense_classifier.dart").write_text(DART_HELPER)

    # Zip bundle
    zip_path = Path(f"/tmp/AquaSense_V8_{stamp}.zip")
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for p in out_local.rglob("*"):
            if p.is_file():
                z.write(p, p.relative_to(out_local.parent))
    print(f"\nBundle created: {zip_path} ({zip_path.stat().st_size / 1e6:.1f} MB)", flush=True)

    # Copy to target output directory (e.g. /gcs/<bucket>/AquaSense_V8_output/<stamp>)
    out_target.mkdir(parents=True, exist_ok=True)
    shutil.copytree(out_local, out_target / out_local.name, dirs_exist_ok=True)
    shutil.copy2(zip_path, out_target / zip_path.name)
    print(f"Copied outputs to: {out_target}", flush=True)
    print("\n=== SUMMARY ===")
    print(summary.to_string(index=False), flush=True)


if __name__ == "__main__":
    main()
