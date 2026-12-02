import 'dart:async';

import 'package:flutter/material.dart';

void ignoreOverflowErrors(
  FlutterErrorDetails details, {
  bool forceReport = false,
}) {
  bool isIgnoredError = false;

  final exception = details.exception;
  final errorMessage = details.exceptionAsString();
  final isOverflowError =
      errorMessage.startsWith('A RenderFlex overflowed by') ||
          (exception is FlutterError &&
              exception.diagnostics.any(
                (diagnostic) => diagnostic.value.toString().startsWith(
                      'A RenderFlex overflowed by',
                    ),
              ));
  final isUnableToLoadAsset = errorMessage.startsWith('Unable to load asset') ||
      (exception is FlutterError &&
          exception.diagnostics.any(
            (diagnostic) => diagnostic.value.toString().startsWith(
                  'Unable to load asset',
                ),
          ));
  if (exception is FlutterError) {
    isIgnoredError = isOverflowError || isUnableToLoadAsset;
  }

  if (!isIgnoredError) {
    Zone.current.handleUncaughtError(
      details.exception,
      details.stack ?? StackTrace.current,
    );
  }
}
