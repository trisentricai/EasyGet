import 'package:flutter/material.dart';
import 'package:iconly_plus/iconly_plus.dart';

/// One Iconly vocabulary for the customer app's primary surfaces.
///
/// Bold marks the active/selected state; Broken is the default monoline
/// state. Keeping the mapping here means screens do not need to know which
/// Iconly family or glyph name backs a given action.
abstract final class AppIcons {
  // Bottom navigation
  static const home = IconlyBroken.home;
  static const homeSelected = IconlyBold.home;
  static const browse = IconlyBroken.category;
  static const browseSelected = IconlyBold.category;
  static const search = IconlyBroken.search;
  static const searchSelected = IconlyBold.search;
  static const cart = IconlyBroken.bag;
  static const cartSelected = IconlyBold.bag;

  // Home, browse and search chrome
  static const account = IconlyBroken.profile;
  static const notification = IconlyBroken.notification;
  static const location = IconlyBroken.location;
  static const dropdown = IconlyBroken.arrowDown;
  static const mic = IconlyBroken.voice;
  static const stop = Icons.stop_circle;
  static const filter = IconlyBroken.filter;
  static const offer = IconlyBroken.discount;
  static const timer = IconlyBroken.timeCircle;
  static const forward = IconlyBroken.arrowRight;
  static const back = IconlyBroken.arrowLeft;
  static const close = IconlyBroken.timesQuare;
  static const check = IconlyBroken.tickSquare;

  // Commerce and account rows
  static const bag = IconlyBroken.bag;
  static const delivery = IconlyBroken.work;
  static const wallet = IconlyBroken.wallet;
  static const heart = IconlyBroken.heart;
  static const heartSelected = IconlyBold.heart;
  static const review = IconlyBroken.star;
  static const coupon = IconlyBroken.ticketStar;
  static const help = IconlyBroken.infoCircle;
  static const appearance = IconlyBroken.setting;
  static const edit = IconlyBroken.edit;
  static const referral = IconlyBroken.user2;
  static const spin = IconlyBroken.game;
  static const star = IconlyBold.star;
  static const starOutline = IconlyBroken.star;
  static const plus = IconlyBold.plus;
  static const image = IconlyBroken.image;
  static const imageBroken = IconlyBroken.image2;

  // Iconly has no minus glyph; keep the Material glyph for decrement controls
  // rather than substituting an unrelated mark.
  static const minus = Icons.remove;
}
