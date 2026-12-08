function [OPTIONS, selected_source, cellstruct] = be_create_clusters(VertConn, scores, OPTIONS)
%CREATE_CLUSTERS Creates clusters with a neighbor matrix.
%   C = CREATE_CLUSTERS(NEIGHBORS, SCORES,OPTIONS)
%   returns a 1xNS  matrix in C with a cluster number for each dipole.
%   Cluster 0 is the null parcel.
%   NEIGHBORS is the neighbor matrix (0s on the diagonal).  
%   SCORES is a 1xNS matrix of score for each dipole.
%   OPTIONS.neighborhood_order is the is the level of neighborhood for 
%   each cluster, it represents the spatial extent of a cluster.
%   OPTIONS.MSP_scores_threshold is the threshold above wich every dipole 
%   will be selected, based on their score.  
%   If THRESHOLD is set to 0 every dipole will be part of a cluster, i.e.
%   the null parcel will be empty.
%
%   NOTE1:
%   Clusters will be created until one of the conditions is reached.
%   Conditions are : No more dipoles have a SCORE above the THRESHOLD
%
%   NOTE2:
%   A cluster must have at least OPTIONS.clustering.min_vertex dipoles
%   (default: 3) to be created.
%
%   NOTE3:
%   Each cluster is a single connected component of the mesh. Free dipoles
%   (above threshold but not in any cluster) are merged to an adjacent
%   cluster using direct neighbors only (VertConn), not the
%   neighborhood_order-th power of the matrix. Free dipoles that cannot be
%   attached to any cluster (e.g. isolated vertices) stay in the null parcel.
%
%% ==============================================
% Copyright (C) 2011 - LATIS Team
%
%  Authors: LATIS team, 2011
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

% Default options settings
Def_OPTIONS.clustering = struct(...
                                'neighborhood_order',   4, ...
                                'MSP_scores_threshold', 0, ...
                                'min_vertex',           3);

% Return empty OPTIONS structure
if (nargin == 0)
    OPTIONS = Def_OPTIONS;
    return
end
% Check field names of passed OPTIONS and fill missing ones with default values
OPTIONS = be_struct_copy_fields(OPTIONS, Def_OPTIONS, {'clustering'});
clear Def_OPTIONS

% Initialization
% Number of sources
nb_sources = numel(scores);

% Outputs are always assigned, even on early return
selected_source = zeros(nb_sources,1);
cellstruct      = {};

% Sort the scores then find which indices are greater than the threshold
[sorted_scores, indices] = sort(scores,'descend');

nSource = nb_sources;
if OPTIONS.clustering.MSP_scores_threshold
    nSource = find(sorted_scores >= OPTIONS.clustering.MSP_scores_threshold, 1, 'last');
end

% nSource is empty if no score is greater than the threshold
if isempty(nSource)
    return;
end

% Initialization
cluster_no = 1;

% Cluster creation
% Clusters will be created until one of the condition is reached.
% Conditions are the threshold and the number parameters
for (iSource  = 1:nSource)
    % The node with the highest score is selected
    node = indices(iSource);

    % Verification that the node is not part of a cluster
    if selected_source(node) > 0
        continue
    end

    % Get the unassigned vertices
    available = find(selected_source == 0);
    seed = find(available == node);

    % Build the graph from the remaining vertices
    G = graph(VertConn(available, available));

    % Find the component containing the selected node
    idx = available(nearest(G, seed, OPTIONS.clustering.neighborhood_order));
    idx = [node; idx];

    % Saving the cluster if its big enough (by default: 3 dipoles)
    if numel(idx) >= OPTIONS.clustering.min_vertex
        selected_source(idx) = cluster_no;
        cluster_no = cluster_no + 1;
    end
end

% After the first pass is completed, we make sure that all the dipoles over
% the threshold were selected.
% The 'free' dipoles are merged to the lowest nearest cluster.
free_nodes = indices(selected_source(indices(1:nSource))==0);
free_nodes = free_nodes(:);
nStall     = 0;    % consecutive free nodes that could not be attached

% Stop when a full pass over the queue attaches nothing: the remaining
% nodes have no labelled neighbor and never will (isolated vertices, or
% components that never reached min_vertex). They stay in the null parcel.
while ~isempty(free_nodes) && nStall < numel(free_nodes)
    freeNode = free_nodes(1);

    % Labels of the direct neighbors of the free node (excluding null parcel)
    neighborLabels = selected_source(VertConn(freeNode,:));
    neighborLabels = neighborLabels(neighborLabels > 0);

    if ~isempty(neighborLabels)
        % Attach the free node to the lowest-numbered adjacent cluster
        selected_source(freeNode) = min(neighborLabels);
        free_nodes(1) = [];
        nStall = 0;
    else
        % Retry later: a neighbor may get labelled in the meantime
        free_nodes = [free_nodes(2:end); freeNode];
        nStall = nStall + 1;
    end
end

if nargout > 2
    cellstruct = cell(1, max(selected_source));
    for iSource = 1 : max(selected_source)
        cellstruct(iSource) = {find(selected_source == iSource)'};
    end
end

end
