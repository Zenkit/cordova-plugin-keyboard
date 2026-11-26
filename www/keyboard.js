/*
 *
 * Licensed to the Apache Software Foundation (ASF) under one
 * or more contributor license agreements.  See the NOTICE file
 * distributed with this work for additional information
 * regarding copyright ownership.  The ASF licenses this file
 * to you under the Apache License, Version 2.0 (the
 * "License"); you may not use this file except in compliance
 * with the License.  You may obtain a copy of the License at
 *
 *   http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing,
 * software distributed under the License is distributed on an
 * "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 * KIND, either express or implied.  See the License for the
 * specific language governing permissions and limitations
 * under the License.
 *
*/

var cordova = require('cordova');
var exec = require('cordova/exec');

var isNil = function (value) {
    return value === undefined || value === null;
};

var Keyboard = { isVisible: false };

window.addEventListener('keyboardDidShow', function () {
    Keyboard.isVisible = true;
});

window.addEventListener('keyboardDidHide', function () {
    Keyboard.isVisible = false;
});

Keyboard.keyboardShrinksView = function (shrink, success, failure) {
    var args = isNil(shrink) ? [] : [shrink];
    exec(success, failure, 'Keyboard', 'keyboardShrinksView', args);
};

Keyboard.hideFormAccessoryBar = function (hide, success, failure) {
    var args = isNil(hide) ? [] : [hide];
    exec(success, failure, 'Keyboard', 'hideFormAccessoryBar', args);
};

Keyboard.keyboardDisablesScrolling = function (disable, success, failure) {
    var args = isNil(disable) ? [] : [disable];
    exec(success, failure, 'Keyboard', 'keyboardDisablesScrolling', args);
};

Keyboard.show = function (success, failure) {
    exec(success, failure, 'Keyboard', 'show', []);
};

Keyboard.hide = function (success, failure) {
    exec(success, failure, 'Keyboard', 'hide', []);
};

Keyboard.setKeyboardStyle = function (style) {
    exec(null, null, 'Keyboard', 'setKeyboardStyle', [style]);
};

module.exports = Keyboard;
