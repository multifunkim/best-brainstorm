function [OPTIONS] = be_selected_coeff(WM, obj, OPTIONS)
% BE_SELECTED_COEFF selects the wavelet coefficients to run the localization. 
% Only the boxes in the temporal interval of interest (TimeSegment) are kept
% (a box is kept if more than the half is included in the TimeSegment). 
% Only the boxes in the selected scale are kept.
% A maximum of 99% of the energy is kept. (except for nirs - keeping all the
% power)
%
% With several modalities, a box is localized if it was selected in at
% least one modality.
%
% Pipeline (all steps work on label structures, see be_wavelet_box_labels):
%   1. take the box labels of each modality (obj.box_labels)
%   2. per modality: drop edge and approximation boxes
%      (OPTIONS.wavelet.edge_boxes), keep the strongest boxes (power),
%      keep those in the time window and selected scales
%   3. union over modalities (isSelected)
%   4. sort the selected boxes by power (mean over modalities)
%   5. export to the legacy OPTIONS fields  (here, to_matrix)

% NOTES:
%     - This function is not optimized for stand-alone command calls.
%     - Please use the generic BST_SOURCEIMAGING function, or the GUI.a
%
% INPUTS:
%     - WM      : Data matrix (wavelet rep.) to be reconstructed using MEM
%     - obj     : Wavelet coefficients
%     - OPTIONS : Structure of parameters (described in be_main.m)
%
% OUTPUTS:
%     - Results : Structure
%          |- OPTIONS       : Keep track of parameters
%                           with the seleted wavelet coefficients
%                           OPTIONS.automatic.selected_samples (7 x nboxes):
%                               [index; scale; k; t_start; t_end; time; modality]
%                           OPTIONS.automatic.Modality(i).selected_jk (6 x nboxes):
%                               [index; scale; k; t_start; t_end; time]
%                           OPTIONS.automatic.selected_values{i} (3 x nboxes):
%                               [power; energy (%); 1]
%                           Boxes are the union over modalities, sorted by
%                           decreasing power. Energy is relative to the
%                           final selection of the modality.
%
%
%% ==============================================
% Copyright (C) 2012 - LATIS Team
%
%  Authors: LATIS, 2012
%
%% ==============================================
% License 
%
% BEst is free software: you can redistribute it and/or modify
%    it under the terms of the GNU General Public License as published by
%    the Free Software Foundation, either version 3 of the License, or
%    (at your option) any later version.
%
%    BEst is distributed in the hope that it will be useful,
%    but WITHOUT ANY WARRANTY; without even the implied warranty of
%    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
%    GNU General Public License for more details.
%
%    You should have received a copy of the GNU General Public License
%    along with BEst. If not, see <http://www.gnu.org/licenses/>.
% -------------------------------------------------------------------------   

    n_boxes = size(WM{1}, 2);  % number of boxes (extended)
    
    % By default, we keep 99pc of power for EEG/MEG, 100% of power for fNIRS
    pc_power = OPTIONS.wavelet.energy_threshold;
    
    % Number of boxes treated as edge effect at each border of each scale of
    % the EXTENDED data (see edge_dist in be_wavelet_box_labels).
    % Edge boxes are removed BEFORE the power selection, so they do not count
    % in the total power.
    n_edge = OPTIONS.wavelet.edge_boxes;
    
    % Time window of interest (within the data)
    t1 = max(OPTIONS.mandatory.DataTime(1),   OPTIONS.optional.TimeSegment(1));
    t2 = min(OPTIONS.mandatory.DataTime(end), OPTIONS.optional.TimeSegment(end));
    
    % Scales of interest (empty = all scales of the decomposition, which are
    % the same for every modality)
    if isempty(OPTIONS.wavelet.selected_scales)
        if OPTIONS.optional.verbose
            fprintf('%s, No specific scales selected\n', OPTIONS.mandatory.pipeline);
        end
        OPTIONS.wavelet.selected_scales = OPTIONS.automatic.scales(1,:);
    end
    
    nmod = length(OPTIONS.mandatory.DataTypes);
    
    %% === 2-3. Select per modality, keep the union
    isSelected = false(1, n_boxes);
    
    for iMod = 1:nmod
        Labels = obj.box_labels(iMod);
    
        % remove edge and approximation boxes, then select by power
        Labels      = be_labels_subset(Labels, Labels.edge_dist >= n_edge & ~Labels.is_approx);
        SelectedBox = be_select_boxes_by_power(Labels, pc_power);
    
        % select by time and scale
        in_time  = box_in_window(SelectedBox, t1, t2, false);
        in_scale = ismember(SelectedBox.scale, OPTIONS.wavelet.selected_scales);
    
        isSelected(SelectedBox.index(in_time & in_scale)) = true;
    end
    
    %% === 4. Selected boxes, sorted by power (mean over modalities)
    % power of each box in each modality, aligned on the box index
    power_mod = nan(nmod, n_boxes);
    for iMod = 1:nmod
        Labels = obj.box_labels(iMod);
        power_mod(iMod, Labels.index) = Labels.power;
    end
    
    % geometry is identical across modalities: take it from the first one
    Labels = obj.box_labels(1);
    Fused  = be_labels_subset(Labels, isSelected(Labels.index));
    Fused.power    = mean(power_mod(:, Fused.index), 1);
    Fused.modality = ones(1, numel(Fused.index));
    Fused = be_sort_labels_by_power(Fused);
    
    % Keep only strongest t-f box
    if OPTIONS.wavelet.single_box
        Fused = be_labels_subset(Fused, 1:min(1, numel(Fused.index)));
    end
    
    %% === 5. Export to the legacy fields
    OPTIONS.automatic.selected_samples = to_matrix(Fused, true);
    
    % per-modality bookkeeping kept for downstream code
    for iMod = 1:nmod
        Labels      = obj.box_labels(iMod);
        SelectedBox = be_labels_subset(Labels, isSelected(Labels.index));
        SelectedBox = be_sort_labels_by_power(SelectedBox);
        SelectedBox.energy = 100*SelectedBox.power/sum(SelectedBox.power);
    
        OPTIONS.automatic.Modality(iMod).selected_jk = to_matrix(SelectedBox, false);
        OPTIONS.automatic.selected_values{iMod} = [SelectedBox.power ; SelectedBox.energy ; ones(1, numel(SelectedBox.index))];
    end
    
    if OPTIONS.optional.verbose
        fprintf('%s, wavelet selected boxes: you kept %d t-f boxes over a total of %d. (%.1f %% of the total energy) \n', OPTIONS.mandatory.pipeline, numel(Fused.index), n_boxes, 100*pc_power);
    end

end


% -------------------------------------------------------------------------
function in_win = box_in_window(L, t1, t2, touch_is_inside)
% True for boxes that overlap [t1, t2], using the box extent
% [L.t_start, L.t_end]. touch_is_inside decides whether a box that only
% touches t1 or t2 counts as inside.
    if touch_is_inside
        in_win = ~((L.t_end <  t1) | (L.t_start >  t2));
    else
        in_win = ~((L.t_end <= t1) | (L.t_start >= t2));
    end
end

% -------------------------------------------------------------------------
function M = to_matrix(L, with_modality)
% Legacy matrix layout expected by downstream code.
    M = [L.index ; L.scale ; L.k ; L.t_start ; L.t_end ; L.time];
    if with_modality
        M = [M ; L.modality];
    end
end

function L = be_sort_labels_by_power(L)
% BE_SORT_LABELS_BY_POWER sorts the boxes of a label structure by
% decreasing power (field L.power). Nothing is removed.

    [~, I] = sort(L.power, 'descend');
    L = be_labels_subset(L, I);

end

function S = be_select_boxes_by_power(Labels, pc_power)
% BE_SELECT_BOXES_BY_POWER keeps the strongest boxes of one modality until
% pc_power (0-1) of the total power is reached.
%
%   INPUTS:
%       -   Labels   :   structure from be_wavelet_box_labels
%       -   pc_power :   fraction of the power to keep (e.g. 0.99)
%
%   OUTPUTS:
%       -   S        :   Labels restricted to the kept boxes, ordered by
%                        decreasing power, with an extra field
%           .energy  :   100*power/sum(kept power), in %

    L  = be_sort_labels_by_power(Labels);
    Ic = find(cumsum(L.power)/sum(L.power) <= pc_power, 1, 'last');
    
    S        = be_labels_subset(L, 1:Ic);
    S.energy = 100*S.power/sum(S.power);

end
